import Foundation
import NaturalLanguage
import os
@preconcurrency import Translation

/// Traduce los textos que salen en la cámara (carteles, menús…) al idioma principal del usuario.
/// Cada bloque puede estar en un idioma distinto: se detecta con `NLLanguageRecognizer` y se
/// traduce desde ese idioma (03/11/2026, "traducir con la cámara").
///
/// Guarda lo ya traducido (`cache`): la cámara entrega el mismo texto en cada fotograma y no hay
/// que volver a traducirlo. Las sesiones de traducción, una por par de idiomas, se crean fuera del
/// hilo principal y fuera del bloqueo, igual que en `TranslationBridge` (lección del cuelgue al
/// pulsar Iniciar, 26/10/2026). Sesiones con lo instalado (`installedSource`): nunca sacan avisos;
/// si el idioma del cartel no está descargado, no se traduce (`missingLanguages` lo cuenta).
nonisolated final class CameraTextTranslator: @unchecked Sendable {
    private struct State {
        var cache: [String: String] = [:]
        var sessions: [String: AnyObject] = [:]
        /// Idiomas detectados que no se han podido traducir (sin descargar).
        var missing: Set<String> = []
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    /// Los idiomas vistos en la cámara que no están descargados ("de", "ja"…), para avisar.
    var missingLanguages: Set<String> {
        state.withLockUnchecked { $0.missing }
    }

    /// La traducción al idioma principal, o `nil` si no hace falta (ya está en ese idioma), no se
    /// sabe en qué idioma está, o no se puede (idioma sin descargar; en iOS 18 no hay sesión propia).
    @concurrent
    func translate(_ text: String) async -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        if let cached = state.withLockUnchecked({ $0.cache[trimmed] }) {
            return cached.isEmpty ? nil : cached
        }
        let target = ConversationLanguage.mine
        guard let source = Self.detectLanguage(of: trimmed),
              source.languageCode?.identifier != target.languageCode else {
            state.withLockUnchecked { $0.cache[trimmed] = "" }
            return nil
        }
        guard #available(iOS 26.0, *) else { return nil }
        let key = "\(source.minimalIdentifier)>\(target.translationLanguage.minimalIdentifier)"
        let existing = state.withLockUnchecked { $0.sessions[key] as? TranslationSession }
        let session: TranslationSession
        if let existing {
            session = existing
        } else {
            session = TranslationSession(installedSource: source, target: target.translationLanguage)
            state.withLockUnchecked { $0.sessions[key] = session }
        }
        do {
            let result = try await session.translate(trimmed).targetText
            state.withLockUnchecked { $0.cache[trimmed] = result }
            return result
        } catch {
            let code = source.languageCode?.identifier ?? source.minimalIdentifier
            state.withLockUnchecked { $0.missing.insert(code) }
            return nil
        }
    }

    /// El idioma del texto, como lo entiende Translation (el chino con su escritura). Con poco
    /// texto, solo si está bastante claro.
    private static func detectLanguage(of text: String) -> Locale.Language? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let (language, probability) = recognizer.languageHypotheses(withMaximum: 1).first,
              probability > 0.5, language != .undetermined else { return nil }
        return Locale.Language(identifier: language.rawValue)
    }
}
