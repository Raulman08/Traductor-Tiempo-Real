import Foundation
import Testing
@testable import TranslatorApp

@Suite("Repaso por idiomas")
struct StudyTests {
    /// Si esto fallara, al abrir el Repaso desaparecerían todas las frases guardadas.
    @Test("Lee las frases guardadas antes de haber idiomas: van a Inglés")
    func decodesOldCards() throws {
        let json = #"""
        [{"id":"9F1C2B7E-3A4D-4B5C-8D6E-1F2A3B4C5D6E","english":"Thanks for asking","spanish":"Gracias por preguntar",
          "createdAt":"2026-10-22T10:00:00Z","level":2,"dueAt":"2026-10-25T10:00:00Z","timesReviewed":3}]
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let cards = try decoder.decode([StudyCard].self, from: Data(json.utf8))
        #expect(cards.count == 1)
        #expect(cards[0].foreign == "Thanks for asking")
        #expect(cards[0].language == .english)
        #expect(cards[0].level == 2)
        #expect(cards[0].explanation == nil)
    }

    @Test("Una frase en chino se guarda y se lee con su idioma")
    func roundTripWithLanguage() throws {
        let card = StudyCard(foreign: "谢谢", meaning: "Gracias", language: ConversationLanguage(identifier: "zh-CN"))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(StudyCard.self, from: encoder.encode(card))
        #expect(decoded.language.identifier == "zh-CN")
        #expect(decoded.foreign == "谢谢")
    }

    @Test("Inglés: «I am fine» cuenta como «I'm fine»")
    func englishContractions() {
        let score = PracticeScoring.score(target: "I'm fine", heard: [], heardText: "I am fine", language: .english)
        #expect(score.isCorrect)
        #expect(score.separator == " ")
    }

    @Test("Chino: se compara carácter a carácter, aunque el reconocedor parta distinto")
    func chineseByCharacters() {
        let chinese = ConversationLanguage(identifier: "zh-CN")
        let heard = [SpeechPractice.HeardWord(word: "今", confidence: 0.9), SpeechPractice.HeardWord(word: "天很好", confidence: 0.9)]
        let score = PracticeScoring.score(target: "今天很好。", heard: heard, heardText: "今天很好", language: chinese)
        #expect(score.isCorrect)
        #expect(score.separator == "")
    }

    @Test("Chino: si falta media frase, no vale")
    func chineseMissingPart() {
        let chinese = ConversationLanguage(identifier: "zh-CN")
        let score = PracticeScoring.score(target: "我今天很好", heard: [], heardText: "我", language: chinese)
        #expect(!score.isCorrect)
    }
}

@Suite("Explicación con IA")
struct StudyExplanationTests {
    @Test("Se guarda y se vuelve a leer con cada palabra y su traducción")
    func roundTrip() throws {
        guard #available(iOS 26.0, *) else { return }
        let explanation = StudyExplanation(
            items: [
                .init(text: "Hello", translation: "Hola", explanation: "Saludo común.", romanization: nil, sounds: "je-LOU"),
                .init(text: "how are you", translation: "cómo estás", explanation: "Pregunta hecha.", romanization: nil, sounds: nil),
            ],
            example: nil
        )
        let decoded = try #require(StudyExplanation.decode(explanation.encoded))
        #expect(decoded.items.map(\.translation) == ["Hola", "cómo estás"])
        #expect(decoded.items[0].sounds == "je-LOU")
    }

    @Test("Las del primer formato (con «pronunciation» general y sin «sounds») se siguen leyendo")
    func firstStructuredFormat() throws {
        guard #available(iOS 26.0, *) else { return }
        let json = #"{"items":[{"text":"hello","translation":"hola","explanation":"Saludo."}],"pronunciation":"Largo y confuso."}"#
        let decoded = try #require(StudyExplanation.decode(json))
        #expect(decoded.items[0].sounds == nil)
    }

    @Test("Una explicación de antes (texto) no se toma por la nueva")
    func oldTextIsNotStructured() {
        guard #available(iOS 26.0, *) else { return }
        #expect(StudyExplanation.decode("**Hello**: Saludo común") == nil)
    }
}

@Suite("Repaso en el idioma principal")
struct StudyLocalizationTests {
    @Test("Al cambiar de idioma principal se guarda el significado de antes y se recupera al volver")
    func switchAndBack() {
        var card = StudyCard(foreign: "你好", meaning: "Hola", language: ConversationLanguage(identifier: "zh-CN"), meaningLanguage: .spanish)
        card.setExplanation("Explicación en español", in: .spanish)
        card.switchMeaning(to: .english, meaning: "Hello")
        #expect(card.meaning == "Hello")
        #expect(card.meaningLanguage == .english)
        #expect(card.explanation == nil)
        #expect(card.savedMeaning(in: .spanish) == "Hola")

        card.switchMeaning(to: .spanish, meaning: card.savedMeaning(in: .spanish) ?? "")
        #expect(card.meaning == "Hola")
        #expect(card.explanation == "Explicación en español")
        #expect(card.savedMeaning(in: .english) == "Hello")
    }
}
