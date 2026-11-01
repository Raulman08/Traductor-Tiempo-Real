import Foundation
import Observation

/// Una sesión completa (de "Iniciar" a "Detener") guardada para poder repasarla más tarde.
struct SavedConversation: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    let createdAt: Date
    /// `var`: las frases se pueden corregir a mano desde el historial.
    var exchanges: [ConversationExchange]
    /// Resumen generado con Apple Intelligence (`ConversationAssistant`), si se ha pedido.
    /// Opcional: las conversaciones guardadas antes de existir este campo se siguen leyendo bien.
    var summary: String?

    init(name: String, createdAt: Date, exchanges: [ConversationExchange]) {
        self.id = UUID()
        self.name = name
        self.createdAt = createdAt
        self.exchanges = exchanges
    }
}

/// Persiste las conversaciones guardadas en un JSON en `Documents` — no hace falta SwiftData ni
/// un servidor para una lista que el usuario gestiona a mano (ver/renombrar/borrar); cero
/// dependencias de pago, como el resto del proyecto.
@MainActor
@Observable
final class ConversationStore {
    private(set) var conversations: [SavedConversation] = []
    private let fileURL: URL

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = documents.appendingPathComponent("conversations.json")
        load()
    }

    /// Llamado desde `SessionViewModel.stopSession()` con todo lo dicho en la sesión que acaba
    /// de terminar. Las sesiones sin ninguna frase (iniciar y parar sin hablar) no generan una
    /// conversación guardada vacía.
    /// `title`: para las conversaciones del modo de dos iPhones, "Con <nombre>", que se antepone
    /// a la fecha.
    func save(_ exchanges: [ConversationExchange], title: String? = nil) {
        guard !exchanges.isEmpty else { return }
        let date = Self.defaultName(for: .now)
        let conversation = SavedConversation(
            name: title.map { "\($0) · \(date)" } ?? date,  // "Con Raúl · fecha" (el título ya viene traducido)
            createdAt: .now,
            exchanges: exchanges
        )
        conversations.insert(conversation, at: 0)
        persist()
    }

    func rename(_ id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].name = trimmed
        persist()
    }

    func setSummary(_ summary: String, for id: UUID) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].summary = summary
        persist()
    }

    func delete(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        persist()
    }

    /// Corrección a mano de una frase de una conversación guardada.
    func updateExchange(_ exchangeID: UUID, in conversationID: UUID, original: String, translation: String) {
        guard let conversationIndex = conversations.firstIndex(where: { $0.id == conversationID }),
              let exchangeIndex = conversations[conversationIndex].exchanges.firstIndex(where: { $0.id == exchangeID })
        else { return }
        conversations[conversationIndex].exchanges[exchangeIndex].update(original: original, translation: translation)
        persist()
    }

    /// Borrado de varias a la vez (modo "Seleccionar" de `SavedConversationsView`): un único
    /// guardado del JSON en vez de uno por conversación.
    func delete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        conversations.removeAll { ids.contains($0.id) }
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        conversations = (try? decoder.decode([SavedConversation].self, from: data)) ?? []
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(conversations) else { return }
        DiskWriter.write(data, to: fileURL)
    }

    private static func defaultName(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        // En el idioma del iPhone (antes fijo en español).
        formatter.locale = .current
        return formatter.string(from: date)
    }
}

/// Escribe los JSON de la app (conversaciones, repaso) en disco fuera del hilo principal: el de
/// conversaciones se reescribe entero en cada cambio y crece con el historial (mejora de
/// rendimiento, 22/10/2026). Cola en serie: las escrituras se hacen en el orden en que se piden,
/// así que una versión vieja nunca pisa a una nueva.
nonisolated enum DiskWriter {
    private static let queue = DispatchQueue(label: "com.example.traductor.disk", qos: .utility)

    static func write(_ data: Data, to url: URL) {
        queue.async {
            try? data.write(to: url, options: .atomic)
        }
    }
}
