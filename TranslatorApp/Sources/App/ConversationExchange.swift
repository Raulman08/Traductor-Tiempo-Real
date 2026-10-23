import Foundation

/// Una frase dicha en inglés emparejada con su traducción al español — la unidad mínima tanto
/// del historial en vivo (`SessionViewModel.exchanges`) como de una conversación guardada
/// (`SavedConversation.exchanges`). El emparejamiento se hace en el propio evento del motor
/// (`TranslationEngineEvent.translatedText(source:target:direction:)`), no reconstruyéndolo a partir del
/// transcript en vivo — ese ya ha pasado a la frase siguiente cuando llega la traducción.
///
/// Siempre hay un texto en inglés y otro en español; `direction` dice cuál de los dos es el
/// original (lo que se dijo) y cuál la traducción, y `speaker` quién lo dijo. Preparación para
/// "Responder hablando" y el modo de dos iPhones (docs/MEJORAS.md, "Plan revisado").
struct ConversationExchange: Identifiable, Codable, Hashable {
    /// Desde el punto de vista de este iPhone. En el modo de dos iPhones, la misma frase es
    /// `.me` en un dispositivo y `.other` en el otro.
    enum Speaker: String, Codable, Hashable {
        /// La otra persona (hasta ahora, la única que hablaba).
        case other
        /// El usuario de este iPhone.
        case me
    }

    let id: UUID
    /// `var`: se pueden corregir a mano (`update(original:translation:)`).
    private(set) var english: String
    private(set) var spanish: String
    let direction: TranslationDirection
    let speaker: Speaker
    /// Palabras del original que el reconocedor no tenía claras: si la traducción suena rara,
    /// probablemente sea por ellas. Se rellena unas décimas después de crear la frase (ver
    /// `TranslationEngineEvent.uncertainWords`), de ahí `var`. Paso 11 de docs/MEJORAS.md.
    var uncertainWords: [String] = []
    /// Corregida a mano por el usuario.
    private(set) var isEdited = false

    init(english: String, spanish: String, direction: TranslationDirection = .englishToSpanish, speaker: Speaker = .other) {
        self.id = UUID()
        self.english = english
        self.spanish = spanish
        self.direction = direction
        self.speaker = speaker
    }

    /// A partir de lo que emite el motor: `original` en el idioma de origen de `direction`.
    init(original: String, translation: String, direction: TranslationDirection, speaker: Speaker) {
        switch direction {
        case .englishToSpanish:
            self.init(english: original, spanish: translation, direction: direction, speaker: speaker)
        case .spanishToEnglish:
            self.init(english: translation, spanish: original, direction: direction, speaker: speaker)
        }
    }

    /// Lo que se dijo de verdad.
    var original: String {
        direction == .englishToSpanish ? english : spanish
    }

    /// La traducción automática.
    var translation: String {
        direction == .englishToSpanish ? spanish : english
    }

    private enum CodingKeys: String, CodingKey {
        case id, english, spanish, direction, speaker, uncertainWords, isEdited
    }

    /// Lectura a mano en vez de la sintetizada: las conversaciones guardadas antes de existir
    /// `direction` y `speaker` no tienen esos campos, y con la sintetizada fallaría la lectura
    /// de TODO el archivo (y desaparecerían todas las conversaciones). Si faltan, eran frases de
    /// la otra persona en inglés traducidas al español, que es lo único que existía.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        english = try container.decode(String.self, forKey: .english)
        spanish = try container.decode(String.self, forKey: .spanish)
        direction = try container.decodeIfPresent(TranslationDirection.self, forKey: .direction) ?? .englishToSpanish
        speaker = try container.decodeIfPresent(Speaker.self, forKey: .speaker) ?? .other
        uncertainWords = try container.decodeIfPresent([String].self, forKey: .uncertainWords) ?? []
        isEdited = try container.decodeIfPresent(Bool.self, forKey: .isEdited) ?? false
    }

    /// Corrección a mano: el usuario ya ha revisado la frase, así que deja de marcar palabras
    /// dudosas.
    mutating func update(original: String, translation: String) {
        switch direction {
        case .englishToSpanish:
            english = original
            spanish = translation
        case .spanishToEnglish:
            spanish = original
            english = translation
        }
        uncertainWords = []
        isEdited = true
    }

    /// Para comparar palabras sin que molesten mayúsculas ni signos ("Rahul," == "rahul").
    static func normalized(_ word: some StringProtocol) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }
}
