import Foundation
import NaturalLanguage
import os
@preconcurrency import Translation

/// Traduce los textos que salen en la cámara (carteles, menús…) al idioma principal del usuario.
/// Cada bloque puede estar en un idioma distinto, así que se decide línea a línea desde qué idioma
/// traducir (`sourceCandidates`) y, si uno no está descargado, se prueba el siguiente
/// (03/11/2026, "traducir con la cámara").
///
/// Guarda lo ya traducido (`cache`): la cámara entrega el mismo texto en cada fotograma y no hay
/// que volver a traducirlo. Las sesiones de traducción, una por par de idiomas, se crean fuera del
/// hilo principal y fuera del bloqueo, igual que en `TranslationBridge` (lección del cuelgue al
/// pulsar Iniciar, 26/10/2026). Sesiones con lo instalado (`installedSource`): nunca sacan avisos;
/// si no hay ningún idioma descargado que sirva, no se traduce (`missingLanguages` lo cuenta).
///
/// Las traducciones van de una en una (`serialized`): en vivo llegan muchas líneas a la vez sobre
/// la misma sesión, sospechoso de que el chino "solo traduzca algunas cosas" (04/11/2026).
nonisolated final class CameraTextTranslator: @unchecked Sendable {
    private struct State {
        var cache: [String: String] = [:]
        var sessions: [String: AnyObject] = [:]
        /// Idiomas detectados que no se han podido traducir (sin descargar).
        var missing: Set<String> = []
        var tail: Task<Void, Never>?
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    /// Los idiomas vistos en la cámara que no se han podido traducir ("de", "ja"…).
    var missingLanguages: Set<String> {
        state.withLockUnchecked { $0.missing }
    }

    /// La traducción al idioma principal, o `nil` si no hace falta (ya está en ese idioma), no se
    /// sabe en qué idioma está, o no se puede (idioma sin descargar; en iOS 18 no hay sesión propia).
    @concurrent
    func translate(_ text: String) async -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isWorthTranslating(trimmed) else { return nil }
        if let cached = state.withLockUnchecked({ $0.cache[trimmed] }) {
            return cached.isEmpty ? nil : cached
        }
        let target = ConversationLanguage.mine
        let candidates = Self.sourceCandidates(for: trimmed, target: target, conversation: .current)
        guard !candidates.isEmpty else {
            state.withLockUnchecked { $0.cache[trimmed] = "" }
            return nil
        }
        guard #available(iOS 26.0, *) else { return nil }
        return await serialized { [self] in
            if let cached = state.withLockUnchecked({ $0.cache[trimmed] }) {
                return cached.isEmpty ? nil : cached
            }
            for source in candidates {
                do {
                    let origin = ConversationLanguage(identifier: source.minimalIdentifier)
                    let result: String
                    if origin.isExternal || target.isExternal {
                        result = try await ExternalTranslation.shared.translate(trimmed, from: origin, to: target)
                    } else {
                        result = try await session(from: source, to: target).translate(trimmed).targetText
                    }
                    state.withLockUnchecked { $0.cache[trimmed] = result }
                    return result
                } catch {
                    print("[Traductor] Cámara: no se pudo traducir desde \(source.minimalIdentifier): \(error) — \"\(trimmed)\"")
                }
            }
            let codes = candidates.map { $0.languageCode?.identifier ?? $0.minimalIdentifier }
            state.withLockUnchecked { $0.missing.formUnion(codes) }
            return nil
        }
    }

    @available(iOS 26.0, *)
    private func session(from source: Locale.Language, to target: ConversationLanguage) -> TranslationSession {
        let key = "\(source.minimalIdentifier)>\(target.translationLanguage.minimalIdentifier)"
        if let existing = state.withLockUnchecked({ $0.sessions[key] as? TranslationSession }) {
            return existing
        }
        let created = TranslationSession(installedSource: source, target: target.translationLanguage)
        state.withLockUnchecked { $0.sessions[key] = created }
        return created
    }

    /// Cada trabajo espera a que acabe el anterior.
    private func serialized(_ work: @escaping @Sendable () async -> String?) async -> String? {
        let task = state.withLockUnchecked { state -> Task<String?, Never> in
            let previous = state.tail
            let task = Task<String?, Never> {
                await previous?.value
                return await work()
            }
            state.tail = Task { _ = await task.value }
            return task
        }
        return await task.value
    }

    // MARK: Desde qué idioma traducir

    /// En chino, japonés o coreano, un carácter ya significa algo (水, 出); si no, al menos dos.
    static func isWorthTranslating(_ text: String) -> Bool {
        guard text.contains(where: { $0.isLetter }) else { return false }
        return text.count >= 2 || script(of: text) != nil
    }

    private enum Script {
        case kana
        case hangul
        case han
    }

    /// La escritura del texto, si es una de estas: es mucho más fiable que el detector de idioma
    /// en líneas cortas. Con kana es japonés aunque también tenga caracteres chinos.
    private static func script(of text: String) -> Script? {
        var hasHan = false
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF: return .kana
            case 0xAC00...0xD7AF, 0x1100...0x11FF: return .hangul
            case 0x4E00...0x9FFF, 0x3400...0x4DBF: hasHan = true
            default: break
            }
        }
        return hasHan ? .han : nil
    }

    /// Los idiomas desde los que probar a traducir, en orden; vacío si no hace falta porque ya
    /// está en el idioma del usuario. El idioma de la otra persona (`conversation`) es el último
    /// recurso: el detector duda mucho con líneas cortas ("Menu", "Salida").
    static func sourceCandidates(
        for text: String,
        target: ConversationLanguage,
        conversation: ConversationLanguage
    ) -> [Locale.Language] {
        var candidates: [Locale.Language]
        switch script(of: text) {
        case .kana:
            candidates = [Locale.Language(identifier: "ja")]
        case .hangul:
            candidates = [Locale.Language(identifier: "ko")]
        case .han:
            // Con el del idioma de la conversación primero: si se está hablando con alguien en
            // japonés o en tradicional, será ese.
            candidates = conversation.languageCode == "ja" ? [Locale.Language(identifier: "ja")] : []
            let chinese = [Locale.Language(identifier: "zh-Hans"), Locale.Language(identifier: "zh-Hant")]
            candidates += conversation.languageCode == "zh"
                ? [conversation.translationLanguage] + chinese.filter { $0 != conversation.translationLanguage }
                : Self.prefersTraditional(text) ? chinese.reversed() : chinese
        case nil:
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            candidates = []
            if let (language, probability) = recognizer.languageHypotheses(withMaximum: 1).first,
               probability > 0.5, language != .undetermined {
                // Seguro de que ya está en el idioma del usuario: nada que hacer.
                if Locale.Language(identifier: language.rawValue).languageCode?.identifier == target.languageCode {
                    return []
                }
                candidates.append(Locale.Language(identifier: language.rawValue))
            }
            candidates.append(conversation.translationLanguage)
        }
        return candidates.filter { $0.languageCode?.identifier != target.languageCode }
    }

    private static func prefersTraditional(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.simplifiedChinese, .traditionalChinese]
        recognizer.processString(text)
        return recognizer.dominantLanguage == .traditionalChinese
    }

    /// Une las líneas de un recuadro para traducirlas juntas (sin espacios en chino o japonés).
    static func joinLines(_ text: String) -> String {
        let separator = script(of: text) == nil || script(of: text) == .hangul ? " " : ""
        return text.replacingOccurrences(of: "\n", with: separator)
    }
}
