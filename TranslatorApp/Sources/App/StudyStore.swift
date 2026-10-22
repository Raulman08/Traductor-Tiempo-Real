import Foundation
import Observation

/// Una frase guardada para aprender inglés (paso 12 de docs/MEJORAS.md): sale de una frase del
/// chat o de una conversación guardada, sea de la otra persona o del propio usuario.
struct StudyCard: Identifiable, Codable, Hashable {
    let id: UUID
    let english: String
    let spanish: String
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

    init(english: String, spanish: String) {
        id = UUID()
        self.english = english
        self.spanish = spanish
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

    var dueCards: [StudyCard] {
        cards.filter { $0.dueAt <= .now }.sorted { $0.dueAt < $1.dueAt }
    }

    func contains(_ exchange: ConversationExchange) -> Bool {
        cards.contains { $0.english == exchange.english && $0.spanish == exchange.spanish }
    }

    /// Guarda la frase si no estaba ya (misma frase en inglés y en español).
    func add(_ exchange: ConversationExchange) {
        guard !contains(exchange) else { return }
        cards.insert(StudyCard(english: exchange.english, spanish: exchange.spanish), at: 0)
        persist()
    }

    /// Palabra o frase escrita a mano por el usuario (botón + del Repaso): para las que sabe
    /// escribir pero no pronunciar. Devuelve su id, o `nil` si ya estaba.
    @discardableResult
    func addManual(english: String, spanish: String, context: String? = nil) -> UUID? {
        guard !cards.contains(where: { $0.english.caseInsensitiveCompare(english) == .orderedSame }) else { return nil }
        var card = StudyCard(english: english, spanish: spanish)
        card.context = context
        cards.insert(card, at: 0)
        persist()
        return card.id
    }

    func delete(_ id: UUID) {
        cards.removeAll { $0.id == id }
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
        cards[index].explanation = explanation
        persist()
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
