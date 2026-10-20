import Foundation

/// Una frase dicha en inglés emparejada con su traducción al español — la unidad mínima tanto
/// del historial en vivo (`SessionViewModel.exchanges`) como de una conversación guardada
/// (`SavedConversation.exchanges`). El emparejamiento se hace en el propio evento del motor
/// (`TranslationEngineEvent.translatedText(source:target:)`), no reconstruyéndolo a partir del
/// transcript en vivo — ese ya ha pasado a la frase siguiente cuando llega la traducción.
struct ConversationExchange: Identifiable, Codable, Hashable {
    let id: UUID
    let english: String
    let spanish: String

    init(english: String, spanish: String) {
        self.id = UUID()
        self.english = english
        self.spanish = spanish
    }
}
