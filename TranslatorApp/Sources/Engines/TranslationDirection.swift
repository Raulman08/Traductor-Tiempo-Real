import Foundation
import NaturalLanguage

/// Sentido de la traducción entre el idioma de la otra persona (`ConversationLanguage.current`) y
/// el del usuario (`ConversationLanguage.mine`).
///
/// Historia de los nombres: hasta el 23/10/2026 era siempre inglés ↔ español (`englishToSpanish`,
/// `spanishToEnglish`); hasta el 01/11/2026, el otro idioma ↔ español (`foreignToSpanish`,
/// `spanishToForeign`). Se mantienen los valores en crudo (`rawValue`) del principio: son los que
/// hay en las conversaciones guardadas y en los mensajes del modo de dos iPhones.
///
/// Todo lo que depende del idioma (reconocedor, par de traducción, voz) sale de aquí, para que
/// los motores no tengan ningún idioma escrito a mano. Se lee en el momento: los motores lo
/// consultan al arrancar, y los idiomas solo se cambian con la conversación parada.
nonisolated enum TranslationDirection: String, Codable, Sendable, CaseIterable {
    /// Lo que dice la otra persona en su idioma → el del usuario.
    case otherToMine = "englishToSpanish"
    /// Lo que dice el usuario en su idioma → el de la otra persona.
    case mineToOther = "spanishToEnglish"

    /// El idioma que se habla en este sentido.
    var sourceLanguage: ConversationLanguage {
        switch self {
        case .otherToMine: .current
        case .mineToOther: .mine
        }
    }

    /// El idioma al que se traduce.
    var targetLanguage: ConversationLanguage {
        switch self {
        case .otherToMine: .mine
        case .mineToOther: .current
        }
    }

    /// Idioma del reconocedor de voz.
    var recognitionLocale: Locale { sourceLanguage.locale }

    /// Idioma que se habla (el del reconocedor), para el detector de idioma de "Detectar idioma".
    var spokenLanguage: NLLanguage { sourceLanguage.nlLanguage }

    /// Par para el framework Translation. Sin región a propósito: "en" → "es" es lo que funciona
    /// probado en el iPhone (con región no arregló nada). El chino lleva la escritura (ver
    /// `ConversationLanguage.translationLanguage`).
    var translationSource: Locale.Language { sourceLanguage.translationLanguage }

    var translationTarget: Locale.Language { targetLanguage.translationLanguage }

    /// Idioma (con región) de la voz que dice la traducción: se prefiere una voz de esa misma
    /// región y, si no hay, cualquiera del idioma (ver `OnDeviceEngine.bestVoice`).
    var voiceLocaleIdentifier: String { targetLanguage.identifier }

    /// Frase corta en el idioma de ORIGEN, para precalentar la traducción.
    var translationWarmUpText: String { sourceLanguage.warmUpPhrase }

    /// Frase corta en el idioma de DESTINO, para precalentar la voz.
    var synthesisWarmUpText: String { targetLanguage.warmUpPhrase }
}
