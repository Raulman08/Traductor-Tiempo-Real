import Foundation
import Observation

/// Una frase guardada para aprender un idioma (paso 12 de docs/MEJORAS.md): sale de una frase
/// del chat o de una conversación guardada, sea de la otra persona o del propio usuario, o se
/// escribe a mano. Cada una en su idioma: el Repaso tiene una sección por idioma (23/10/2026).
struct StudyCard: Identifiable, Codable, Hashable {
    let id: UUID
    /// En el idioma que se aprende. Hasta el 23/10/2026 era siempre inglés y se llamaba
    /// `english`: en disco se sigue guardando con ese nombre.
    let foreign: String
    /// Su significado, en el idioma principal del usuario. Hasta el 01/11/2026 siempre en español
    /// y se llamaba `spanish`: en disco se sigue guardando con ese nombre. Si el usuario cambia de
    /// idioma principal, se traduce al nuevo (`StudyStore.localize(to:)`) y el de antes se guarda
    /// en `otherMeanings` por si vuelve.
    private(set) var meaning: String
    /// Identificador del idioma ("en-US", "zh-CN"…); las de antes no lo tienen: inglés.
    private let languageID: String?
    /// Idioma de `meaning` (en el que se explica); las de antes del 01/11/2026 no lo tienen: español.
    private var meaningLanguageID: String?
    /// Idioma de `explanation`; sin él, el de `meaning`.
    private var explanationLanguageID: String?
    /// Significados y explicaciones en otros idiomas principales que tuvo el usuario (por
    /// identificador de idioma): al volver a uno, se recuperan sin traducir de nuevo.
    private var otherMeanings: [String: String]?
    private var otherExplanations: [String: String]?
    let createdAt: Date
    /// Nivel de repetición espaciada (sistema Leitner): 0 = nueva o fallada; cada acierto sube
    /// uno, hasta `StudyStore.intervals.count - 1`.
    var level: Int
    /// Cuándo toca repasarla.
    var dueAt: Date
    var timesReviewed: Int
    /// Explicación de vocabulario/gramática generada con Apple Intelligence, si se ha pedido.
    var explanation: String?
    /// Si es una parte de una frase ("Guardar una parte…"), la frase completa en inglés donde
    /// apareció: da el sentido que tiene ahí. Opcional: las tarjetas antiguas no lo tienen.
    var context: String?

    var language: ConversationLanguage {
        languageID.map(ConversationLanguage.init(identifier:)) ?? .english
    }

    var meaningLanguage: ConversationLanguage {
        meaningLanguageID.map(ConversationLanguage.init(identifier:)) ?? .spanish
    }

    private var explanationLanguage: ConversationLanguage {
        explanationLanguageID.map(ConversationLanguage.init(identifier:)) ?? meaningLanguage
    }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, level, dueAt, timesReviewed, explanation, context, otherMeanings, otherExplanations
        case foreign = "english"
        case meaning = "spanish"
        case languageID = "language"
        case meaningLanguageID = "meaningLanguage"
        case explanationLanguageID = "explanationLanguage"
    }

    /// La explicación, en el idioma en que se ha generado.
    mutating func setExplanation(_ text: String, in language: ConversationLanguage) {
        explanation = text
        explanationLanguageID = language.identifier
    }

    /// El significado que ya tuvo en ese idioma (si el usuario lo había tenido de principal).
    func savedMeaning(in language: ConversationLanguage) -> String? {
        otherMeanings?.first { ConversationLanguage(identifier: $0.key).languageCode == language.languageCode }?.value
    }

    /// Pasa la tarjeta a otro idioma principal: el significado y la explicación de ahora se
    /// guardan, y se recupera la explicación que hubiera en el nuevo (si no, "Explicar con IA" la
    /// genera en él).
    mutating func switchMeaning(to language: ConversationLanguage, meaning newMeaning: String) {
        var meanings = otherMeanings ?? [:]
        meanings[meaningLanguage.identifier] = meaning
        meanings = meanings.filter { ConversationLanguage(identifier: $0.key).languageCode != language.languageCode }
        otherMeanings = meanings
        meaning = newMeaning
        meaningLanguageID = language.identifier

        var explanations = otherExplanations ?? [:]
        if let explanation {
            explanations[explanationLanguage.identifier] = explanation
        }
        let saved = explanations.first { ConversationLanguage(identifier: $0.key).languageCode == language.languageCode }
        if let saved {
            explanations[saved.key] = nil
        }
        otherExplanations = explanations
        explanation = saved?.value
        explanationLanguageID = saved?.key
    }

    init(foreign: String, meaning: String, language: ConversationLanguage, meaningLanguage: ConversationLanguage = .mine) {
        id = UUID()
        self.foreign = foreign
        self.meaning = meaning
        languageID = language.identifier
        meaningLanguageID = meaningLanguage.identifier
        createdAt = .now
        level = 0
        dueAt = .now
        timesReviewed = 0
    }
}

/// Las frases guardadas para repasar, en un JSON en `Documents` (igual que `ConversationStore`):
/// sin servidor ni dependencias, cero coste.
@MainActor
@Observable
final class StudyStore {
    /// Días hasta el siguiente repaso según el nivel tras acertar. Nivel 0 = repasar ya.
    static let intervals: [Int] = [0, 1, 3, 7, 14, 30]
    /// Cómo fue el repaso de una frase (se practica diciéndola en voz alta, ver
    /// `StudyReviewView`).
    enum ReviewResult {
        /// Dicha bien al primer intento y sin pistas: sube de nivel.
        case firstTry
        /// Dicha bien, pero tras reintentos o con pista/escuchándola: vuelve a empezar, mañana.
        case afterRetries
        /// Saltada sin decirla bien: vuelve a empezar y se pregunta otra vez en esta sesión.
        case skipped
    }

    private(set) var cards: [StudyCard] = []
    private let fileURL: URL

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = documents.appendingPathComponent("study_cards.json")
        load()
    }

    /// Solo el número, sin crear ni ordenar la lista: es lo que muestra la pantalla principal
    /// (punto naranja, menú) y se consulta en cada redibujado.
    var dueCount: Int {
        let now = Date.now
        return cards.reduce(0) { $1.dueAt <= now ? $0 + 1 : $0 }
    }

    // MARK: Por idioma

    /// Una sección del Repaso: las tarjetas de un idioma. Se agrupa por idioma sin región (el
    /// inglés de EE. UU. y el británico van juntos); `language` es el de la más reciente.
    struct LanguageSection: Identifiable {
        let language: ConversationLanguage
        let cards: [StudyCard]
        var id: String { language.languageCode }

        var dueCount: Int {
            let now = Date.now
            return cards.reduce(0) { $1.dueAt <= now ? $0 + 1 : $0 }
        }

        var dueCards: [StudyCard] {
            cards.filter { $0.dueAt <= .now }.sorted { $0.dueAt < $1.dueAt }
        }
    }

    /// Una sección por idioma con alguna tarjeta, por nombre. Se crea sola al guardar la primera.
    var sections: [LanguageSection] {
        Dictionary(grouping: cards) { $0.language.languageCode }
            .values
            .map { LanguageSection(language: $0[0].language, cards: $0) }
            .sorted { $0.language.name.localizedStandardCompare($1.language.name) == .orderedAscending }
    }

    func section(for languageCode: String) -> LanguageSection? {
        let matching = cards.filter { $0.language.languageCode == languageCode }
        guard let first = matching.first else { return nil }
        return LanguageSection(language: first.language, cards: matching)
    }

    func contains(_ exchange: ConversationExchange) -> Bool {
        cards.contains {
            $0.foreign == exchange.foreign && $0.meaning == exchange.mine
                && $0.language.languageCode == exchange.language.languageCode
        }
    }

    /// Guarda la frase en la sección de su idioma si no estaba ya.
    func add(_ exchange: ConversationExchange) {
        guard !contains(exchange) else { return }
        cards.insert(StudyCard(
            foreign: exchange.foreign,
            meaning: exchange.mine,
            language: exchange.language,
            meaningLanguage: exchange.myLanguage
        ), at: 0)
        persist()
    }

    /// Palabra o frase escrita a mano por el usuario (botón + del Repaso): para las que sabe
    /// escribir pero no pronunciar. Devuelve su id, o `nil` si ya estaba en ese idioma.
    @discardableResult
    func addManual(foreign: String, meaning: String, language: ConversationLanguage, context: String? = nil) -> UUID? {
        guard !cards.contains(where: {
            $0.language.languageCode == language.languageCode
                && $0.foreign.caseInsensitiveCompare(foreign) == .orderedSame
        }) else { return nil }
        var card = StudyCard(foreign: foreign, meaning: meaning, language: language)
        card.context = context
        cards.insert(card, at: 0)
        persist()
        return card.id
    }

    func delete(_ id: UUID) {
        cards.removeAll { $0.id == id }
        persist()
    }

    /// Varias a la vez ("Seleccionar" en la sección de un idioma), guardando una sola vez.
    func delete(_ ids: Set<UUID>) {
        cards.removeAll { ids.contains($0.id) }
        persist()
    }

    /// Resultado de un repaso. A la primera: sube un nivel y el siguiente repaso se aleja (1, 3,
    /// 7, 14, 30 días). Tras reintentos: vuelve al nivel 0 y toca mañana (ya se ha practicado
    /// hasta decirla bien). Saltada: nivel 0 y para ya (la sesión la vuelve a preguntar al final).
    func review(_ id: UUID, result: ReviewResult) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].timesReviewed += 1
        switch result {
        case .firstTry:
            let level = min(cards[index].level + 1, Self.intervals.count - 1)
            cards[index].level = level
            cards[index].dueAt = Self.date(inDays: Self.intervals[level])
        case .afterRetries:
            cards[index].level = 0
            cards[index].dueAt = Self.date(inDays: 1)
        case .skipped:
            cards[index].level = 0
            cards[index].dueAt = .now
        }
        persist()
    }

    private static func date(inDays days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
    }

    func setExplanation(_ explanation: String, for id: UUID) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[index].setExplanation(explanation, in: cards[index].meaningLanguage)
        persist()
    }

    /// Hay frases con el significado en otro idioma que el principal (se está traduciendo).
    private(set) var isLocalizing = false

    /// Pone todas las tarjetas en el idioma principal del usuario: el Repaso enseña siempre en él,
    /// aunque se guardaran con otro (petición del usuario, 01/11/2026: "hola, ¿qué tal?" guardada en
    /// español tiene que salir "hello, how are you?" si el principal pasa a inglés). Se traduce
    /// desde el texto que se aprende; si ya se tuvo en ese idioma, se recupera sin traducir. Si
    /// una no se puede traducir (idioma sin descargar), se queda como estaba.
    func localize(to language: ConversationLanguage) async {
        let pending = cards.filter { $0.meaningLanguage.languageCode != language.languageCode }
        guard !pending.isEmpty, !isLocalizing else { return }
        isLocalizing = true
        defer { isLocalizing = false }
        var changed = 0
        for card in pending {
            var meaning = card.savedMeaning(in: language)
            if meaning == nil {
                meaning = try? await TranslationBridge.translate(
                    card.foreign,
                    direction: .otherToMine,
                    language: card.language,
                    mine: language
                )
            }
            guard let meaning, !meaning.isEmpty,
                  let index = cards.firstIndex(where: { $0.id == card.id }) else { continue }
            cards[index].switchMeaning(to: language, meaning: meaning)
            changed += 1
        }
        if changed > 0 {
            print("[Traductor] Repaso: \(changed) frases pasadas al \(language.name)")
            persist()
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        cards = (try? decoder.decode([StudyCard].self, from: data)) ?? []
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(cards) else { return }
        DiskWriter.write(data, to: fileURL)
    }
}
