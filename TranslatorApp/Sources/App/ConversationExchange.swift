import Foundation

/// Una frase dicha en el idioma de la otra persona (o en el del usuario) emparejada con su traducción — la unidad mínima tanto
/// del historial en vivo (`SessionViewModel.exchanges`) como de una conversación guardada
/// (`SavedConversation.exchanges`). El emparejamiento se hace en el propio evento del motor
/// (`TranslationEngineEvent.translatedText(source:target:direction:)`), no reconstruyéndolo a partir del
/// transcript en vivo — ese ya ha pasado a la frase siguiente cuando llega la traducción.
///
/// Siempre hay un texto en el idioma de la otra persona (`foreign`, en `language`) y otro en el
/// del usuario (`mine`, en `myLanguage`); `direction` dice cuál de los dos es el original (lo que se dijo) y cuál la
/// traducción, y `speaker` quién lo dijo. Preparación para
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
    /// En el idioma de la otra persona. Hasta el 23/10/2026 siempre era inglés y se llamaba
    /// `english`: en disco se sigue guardando con ese nombre, para leer lo antiguo.
    /// `var`: se pueden corregir a mano (`update(original:translation:)`).
    private(set) var foreign: String
    /// En el idioma del usuario. Hasta el 01/11/2026 siempre era español y se llamaba `spanish`:
    /// en disco se sigue guardando con ese nombre.
    private(set) var mine: String
    /// Idioma de `foreign` ("en-US", "zh-CN"…). Las frases de antes no lo tienen: eran inglés.
    let language: ConversationLanguage
    /// Idioma de `mine`. Las frases de antes del 01/11/2026 no lo tienen: eran español.
    let myLanguage: ConversationLanguage
    let direction: TranslationDirection
    let speaker: Speaker
    /// Palabras del original que el reconocedor no tenía claras: si la traducción suena rara,
    /// probablemente sea por ellas. Se rellena unas décimas después de crear la frase (ver
    /// `TranslationEngineEvent.uncertainWords`), de ahí `var`. Paso 11 de docs/MEJORAS.md.
    var uncertainWords: [String] = []
    /// Corregida a mano por el usuario.
    private(set) var isEdited = false

    init(
        foreign: String,
        mine: String,
        language: ConversationLanguage = .current,
        myLanguage: ConversationLanguage = .mine,
        direction: TranslationDirection = .otherToMine,
        speaker: Speaker = .other
    ) {
        self.id = UUID()
        self.foreign = foreign
        self.mine = mine
        self.language = language
        self.myLanguage = myLanguage
        self.direction = direction
        self.speaker = speaker
    }

    /// A partir de lo que emite el motor: `original` en el idioma de origen de `direction`. Los
    /// idiomas, los elegidos ahora.
    init(
        original: String,
        translation: String,
        direction: TranslationDirection,
        speaker: Speaker,
        language: ConversationLanguage = .current,
        myLanguage: ConversationLanguage = .mine
    ) {
        switch direction {
        case .otherToMine:
            self.init(foreign: original, mine: translation, language: language, myLanguage: myLanguage, direction: direction, speaker: speaker)
        case .mineToOther:
            self.init(foreign: translation, mine: original, language: language, myLanguage: myLanguage, direction: direction, speaker: speaker)
        }
    }

    /// Lo que se dijo de verdad.
    var original: String {
        direction == .otherToMine ? foreign : mine
    }

    /// La traducción automática.
    var translation: String {
        direction == .otherToMine ? mine : foreign
    }

    /// Nombre del idioma en que se dijo y del de la traducción ("inglés", "español").
    var originalLanguageName: String {
        direction == .otherToMine ? language.name : myLanguage.name
    }

    var translationLanguageName: String {
        direction == .otherToMine ? myLanguage.name : language.name
    }

    private enum CodingKeys: String, CodingKey {
        case id, direction, speaker, uncertainWords, isEdited
        case foreign = "english"
        case mine = "spanish"
        case language, myLanguage
    }

    /// Lectura a mano en vez de la sintetizada: las conversaciones guardadas antes de existir
    /// `direction`, `speaker` o `language` no tienen esos campos, y con la sintetizada fallaría
    /// la lectura de TODO el archivo (y desaparecerían todas las conversaciones). Si faltan,
    /// eran frases de la otra persona en inglés traducidas al español, que es lo único que existía.
    /// Sin `myLanguage` (antes del 01/11/2026), el del usuario era español.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        foreign = try container.decode(String.self, forKey: .foreign)
        mine = try container.decode(String.self, forKey: .mine)
        language = (try container.decodeIfPresent(String.self, forKey: .language))
            .map(ConversationLanguage.init(identifier:)) ?? .english
        myLanguage = (try container.decodeIfPresent(String.self, forKey: .myLanguage))
            .map(ConversationLanguage.init(identifier:)) ?? .spanish
        direction = try container.decodeIfPresent(TranslationDirection.self, forKey: .direction) ?? .otherToMine
        speaker = try container.decodeIfPresent(Speaker.self, forKey: .speaker) ?? .other
        uncertainWords = try container.decodeIfPresent([String].self, forKey: .uncertainWords) ?? []
        isEdited = try container.decodeIfPresent(Bool.self, forKey: .isEdited) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(foreign, forKey: .foreign)
        try container.encode(mine, forKey: .mine)
        try container.encode(language.identifier, forKey: .language)
        try container.encode(myLanguage.identifier, forKey: .myLanguage)
        try container.encode(direction, forKey: .direction)
        try container.encode(speaker, forKey: .speaker)
        try container.encode(uncertainWords, forKey: .uncertainWords)
        try container.encode(isEdited, forKey: .isEdited)
    }

    /// Corrección a mano: el usuario ya ha revisado la frase, así que deja de marcar palabras
    /// dudosas.
    mutating func update(original: String, translation: String) {
        switch direction {
        case .otherToMine:
            foreign = original
            mine = translation
        case .mineToOther:
            mine = original
            foreign = translation
        }
        uncertainWords = []
        isEdited = true
    }

    /// Para comparar palabras sin que molesten mayúsculas ni signos ("Rahul," == "rahul").
    static func normalized(_ word: some StringProtocol) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }
}
