import Foundation
#if canImport(MLKit)
@preconcurrency import MLKit
#endif

/// Traducción con Google ML Kit para los idiomas que Apple no tiene (tagalo, 04/11/2026). Todo en
/// el iPhone tras descargar cada idioma (~30 MB). Se usa solo si uno de los dos idiomas es
/// `isExternal`: para el resto, la traducción de Apple. ML Kit envía a Google métricas de uso y
/// rendimiento (no el texto): hay que declararlo en la política de privacidad.
///
/// En el main actor: solo lanza el trabajo y recibe el resultado (lo pesado va en sus hilos).
@MainActor
final class ExternalTranslation {
    static let shared = ExternalTranslation()

    nonisolated enum Failure: LocalizedError {
        case notDownloaded(String)
        case unsupported(String)
        case unavailable

        var errorDescription: String? {
            switch self {
            case .notDownloaded(let name):
                String(localized: "Falta descargar el \(name). Toca los idiomas arriba para descargarlo.")
            case .unsupported(let name):
                String(localized: "Este traductor no admite el \(name).")
            case .unavailable:
                String(localized: "El traductor para este idioma no está disponible en esta compilación.")
            }
        }
    }

    #if canImport(MLKit)
    /// `Translator` no se debe soltar mientras traduce: se guarda uno por par de idiomas.
    private var translators: [String: Translator] = [:]

    private func mlKitLanguage(_ language: ConversationLanguage) throws -> TranslateLanguage {
        guard let match = TranslateLanguage.allLanguages().first(where: { $0.rawValue == language.modelLanguageCode }) else {
            throw Failure.unsupported(language.name)
        }
        return match
    }

    private func translator(from source: ConversationLanguage, to target: ConversationLanguage) throws -> Translator {
        let key = "\(source.languageCode)>\(target.languageCode)"
        if let existing = translators[key] { return existing }
        let options = TranslatorOptions(sourceLanguage: try mlKitLanguage(source), targetLanguage: try mlKitLanguage(target))
        let created = Translator.translator(options: options)
        translators[key] = created
        return created
    }

    func isDownloaded(_ language: ConversationLanguage) -> Bool {
        guard let mapped = try? mlKitLanguage(language) else { return false }
        return ModelManager.modelManager().isModelDownloaded(TranslateRemoteModel.translateRemoteModel(language: mapped))
    }

    /// Descarga los dos idiomas del par si faltan (la pide el usuario: también con datos móviles).
    func download(_ first: ConversationLanguage, _ second: ConversationLanguage) async throws {
        let translator = try translator(from: first, to: second)
        let conditions = ModelDownloadConditions(allowsCellularAccess: true, allowsBackgroundDownloading: true)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            translator.downloadModelIfNeeded(with: conditions) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    /// Nunca descarga por su cuenta: la descarga se hace en `LanguageSetupView`.
    func translate(_ text: String, from source: ConversationLanguage, to target: ConversationLanguage) async throws -> String {
        for language in [source, target] where !isDownloaded(language) {
            throw Failure.notDownloaded(language.name)
        }
        let translator = try translator(from: source, to: target)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            translator.translate(text) { result, error in
                if let result {
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(throwing: error ?? Failure.unavailable)
                }
            }
        }
    }
    #else
    func isDownloaded(_ language: ConversationLanguage) -> Bool { false }

    func download(_ first: ConversationLanguage, _ second: ConversationLanguage) async throws {
        throw Failure.unavailable
    }

    func translate(_ text: String, from source: ConversationLanguage, to target: ConversationLanguage) async throws -> String {
        throw Failure.unavailable
    }
    #endif
}
