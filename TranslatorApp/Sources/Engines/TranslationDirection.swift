import Foundation
import NaturalLanguage

/// Sentido de la traducción entre el idioma de la otra persona (`ForeignLanguage.current`:
/// inglés por defecto, o el elegido) y el español del usuario.
///
/// Hasta el 23/10/2026 era siempre inglés ↔ español, y los casos se llamaban `englishToSpanish`
/// y `spanishToEnglish`. Se mantienen esos valores en crudo (`rawValue`): son los que hay en las
/// conversaciones guardadas y en los mensajes del modo de dos iPhones.
///
/// Todo lo que depende del idioma (reconocedor, par de traducción, voz) sale de aquí, para que
/// los motores no tengan ningún idioma escrito a mano. Se lee en el momento: los motores lo
/// consultan al arrancar, y el idioma solo se cambia con la conversación parada.
nonisolated enum TranslationDirection: String, Codable, Sendable, CaseIterable {
    /// Lo que dice la otra persona en su idioma → español.
    case foreignToSpanish = "englishToSpanish"
    /// Lo que dice el usuario en español → el idioma de la otra persona.
    case spanishToForeign = "spanishToEnglish"

    /// Idioma del reconocedor de voz.
    var recognitionLocale: Locale {
        switch self {
        case .foreignToSpanish: ForeignLanguage.current.locale
        case .spanishToForeign: Locale(identifier: "es-ES")
        }
    }

    /// Idioma que se habla (el del reconocedor), para el detector de idioma de "Detectar idioma".
    var spokenLanguage: NLLanguage {
        switch self {
        case .foreignToSpanish: ForeignLanguage.current.nlLanguage
        case .spanishToForeign: .spanish
        }
    }

    /// Par para el framework Translation. Sin región a propósito: "en" → "es" es lo que funciona
    /// probado en el iPhone (con "en-US"/"es-ES" se probó en el paso 6 y no arregló nada). El
    /// chino lleva la escritura (ver `ForeignLanguage.translationLanguage`).
    var translationSource: Locale.Language {
        switch self {
        case .foreignToSpanish: ForeignLanguage.current.translationLanguage
        case .spanishToForeign: Locale.Language(identifier: "es")
        }
    }

    var translationTarget: Locale.Language {
        switch self {
        case .foreignToSpanish: Locale.Language(identifier: "es")
        case .spanishToForeign: ForeignLanguage.current.translationLanguage
        }
    }

    /// Idioma (con región) de la voz que dice la traducción: se prefiere una voz de esa misma
    /// región y, si no hay, cualquiera del idioma (ver `OnDeviceEngine.bestVoice`).
    var voiceLocaleIdentifier: String {
        switch self {
        case .foreignToSpanish: "es-ES"
        case .spanishToForeign: ForeignLanguage.current.identifier
        }
    }

    /// Frase corta en el idioma de ORIGEN, para precalentar la traducción.
    var translationWarmUpText: String {
        switch self {
        case .foreignToSpanish: ForeignLanguage.current.warmUpPhrase
        case .spanishToForeign: "Hola."
        }
    }

    /// Frase corta en el idioma de DESTINO, para precalentar la voz.
    var synthesisWarmUpText: String {
        switch self {
        case .foreignToSpanish: "Hola."
        case .spanishToForeign: ForeignLanguage.current.warmUpPhrase
        }
    }
}
