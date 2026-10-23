import Foundation
import NaturalLanguage

/// Sentido de la traducción. La app traduce entre inglés y español; hasta el 21/10/2026 solo en
/// un sentido (lo que dice la otra persona en inglés → español para el usuario). El sentido
/// contrario es la base de "Responder hablando" y del modo de dos iPhones — ver
/// docs/MEJORAS.md, "Plan revisado".
///
/// Todo lo que depende del idioma (reconocedor, par de traducción, voz) sale de aquí, para que
/// `OnDeviceEngine` no tenga ningún idioma escrito a mano.
nonisolated enum TranslationDirection: String, Codable, Sendable, CaseIterable {
    /// Se reconoce inglés y se traduce al español.
    case englishToSpanish
    /// Se reconoce español y se traduce al inglés.
    case spanishToEnglish

    /// Idioma del reconocedor de voz (`SFSpeechRecognizer`).
    var recognitionLocale: Locale {
        switch self {
        case .englishToSpanish: Locale(identifier: "en-US")
        case .spanishToEnglish: Locale(identifier: "es-ES")
        }
    }

    /// Idioma que se habla (el del reconocedor), para el detector de idioma de "Detectar idioma".
    var spokenLanguage: NLLanguage {
        NLLanguage(rawValue: recognitionLocale.language.languageCode?.identifier ?? "und")
    }

    /// Par para el framework Translation. Sin región a propósito: "en" → "es" es lo que funciona
    /// probado en el iPhone (con "en-US"/"es-ES" se probó en el paso 6 y no arregló nada).
    var translationSource: Locale.Language {
        switch self {
        case .englishToSpanish: Locale.Language(identifier: "en")
        case .spanishToEnglish: Locale.Language(identifier: "es")
        }
    }

    var translationTarget: Locale.Language {
        switch self {
        case .englishToSpanish: Locale.Language(identifier: "es")
        case .spanishToEnglish: Locale.Language(identifier: "en")
        }
    }

    /// Prefijo para elegir la mejor voz instalada del idioma de destino.
    var voiceLanguagePrefix: String {
        switch self {
        case .englishToSpanish: "es"
        case .spanishToEnglish: "en"
        }
    }

    /// Voz de respaldo si no se encuentra ninguna instalada del idioma de destino.
    var fallbackVoiceLanguage: String {
        switch self {
        case .englishToSpanish: "es-ES"
        case .spanishToEnglish: "en-US"
        }
    }

    /// Frase corta en el idioma de ORIGEN, para precalentar la traducción.
    var translationWarmUpText: String {
        switch self {
        case .englishToSpanish: "Hello."
        case .spanishToEnglish: "Hola."
        }
    }

    /// Frase corta en el idioma de DESTINO, para precalentar la voz.
    var synthesisWarmUpText: String {
        switch self {
        case .englishToSpanish: "Hola."
        case .spanishToEnglish: "Hello."
        }
    }
}
