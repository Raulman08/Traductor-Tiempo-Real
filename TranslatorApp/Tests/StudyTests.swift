import CoreGraphics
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

@Suite("Traducción sobre el texto de la cámara")
struct TextQuadTests {
    @Test("Texto recto: etiqueta sin girar, con su ancho y su alto")
    func straight() {
        let quad = TextQuad(
            topLeft: CGPoint(x: 10, y: 10), topRight: CGPoint(x: 110, y: 10),
            bottomLeft: CGPoint(x: 10, y: 30), bottomRight: CGPoint(x: 110, y: 30)
        )
        let placement = quad.placement(characterCount: 10)
        #expect(placement.width == 100)
        #expect(placement.height == 20)
        #expect(placement.angle == 0)
        #expect(placement.center == CGPoint(x: 60, y: 20))
    }

    @Test("Texto de lado con las esquinas giradas: etiqueta girada 90°, larga y baja")
    func rotatedCorners() {
        let quad = TextQuad(
            topLeft: CGPoint(x: 30, y: 10), topRight: CGPoint(x: 30, y: 110),
            bottomLeft: CGPoint(x: 10, y: 10), bottomRight: CGPoint(x: 10, y: 110)
        )
        let placement = quad.placement(characterCount: 10)
        #expect(placement.width == 100)
        #expect(placement.height == 20)
        #expect(abs(placement.angle - .pi / 2) < 0.001)
    }

    @Test("Línea de lado con las esquinas rectas: se gira igual (el fallo de la captura)")
    func tallStrip() {
        let quad = TextQuad(
            topLeft: CGPoint(x: 10, y: 10), topRight: CGPoint(x: 30, y: 10),
            bottomLeft: CGPoint(x: 10, y: 110), bottomRight: CGPoint(x: 30, y: 110)
        )
        let placement = quad.placement(characterCount: 20)
        #expect(placement.width == 100)
        #expect(placement.height == 20)
        #expect(abs(placement.angle - .pi / 2) < 0.001)
    }

    @Test("Una letra suelta alta no se gira")
    func singleCharacter() {
        let quad = TextQuad(
            topLeft: CGPoint(x: 10, y: 10), topRight: CGPoint(x: 20, y: 10),
            bottomLeft: CGPoint(x: 10, y: 40), bottomRight: CGPoint(x: 20, y: 40)
        )
        #expect(quad.placement(characterCount: 1).angle == 0)
    }

    @Test("Orden de lectura: por líneas y de izquierda a derecha, también con el texto de lado")
    func readingOrder() {
        let upright: [TextQuad.Placement] = [
            .init(center: CGPoint(x: 50, y: 100), width: 80, height: 20, angle: 0),
            .init(center: CGPoint(x: 150, y: 20), width: 80, height: 20, angle: 0),
            .init(center: CGPoint(x: 50, y: 20), width: 80, height: 20, angle: 0),
        ]
        #expect(TextQuad.readingOrder(of: upright) == [2, 1, 0])
        // Girado 90°: la 1ª línea es la de la derecha, y cada línea se lee de arriba abajo.
        let sideways: [TextQuad.Placement] = [
            .init(center: CGPoint(x: 20, y: 50), width: 80, height: 20, angle: .pi / 2),
            .init(center: CGPoint(x: 100, y: 150), width: 80, height: 20, angle: .pi / 2),
            .init(center: CGPoint(x: 100, y: 50), width: 80, height: 20, angle: .pi / 2),
        ]
        #expect(TextQuad.readingOrder(of: sideways) == [2, 1, 0])
    }
}

@Suite("Idioma de los textos de la cámara")
struct CameraLanguageTests {
    private let spanish = ConversationLanguage.spanish
    private let english = ConversationLanguage.english

    private func codes(_ text: String, target: ConversationLanguage, conversation: ConversationLanguage) -> [String] {
        CameraTextTranslator.sourceCandidates(for: text, target: target, conversation: conversation)
            .compactMap { $0.languageCode?.identifier }
    }

    @Test("Los caracteres chinos se traducen como chino, aunque la línea sea muy corta")
    func chinese() {
        #expect(codes("出口", target: spanish, conversation: english).first == "zh")
        #expect(CameraTextTranslator.isWorthTranslating("水"))
    }

    @Test("Con kana es japonés y con hangul, coreano")
    func japaneseAndKorean() {
        #expect(codes("こんにちは", target: spanish, conversation: english) == ["ja"])
        #expect(codes("안녕하세요", target: spanish, conversation: english) == ["ko"])
    }

    @Test("Si el idioma principal es chino, el texto chino no se traduce")
    func alreadyInTarget() {
        let chinese = ConversationLanguage(identifier: "zh-CN")
        #expect(codes("出口", target: chinese, conversation: english).isEmpty)
    }

    @Test("Una palabra latina dudosa prueba al menos el idioma de la conversación")
    func latinFallback() {
        #expect(codes("Menu", target: spanish, conversation: english).contains("en"))
    }

    @Test("Una letra suelta o solo números no se traducen")
    func notWorthTranslating() {
        #expect(!CameraTextTranslator.isWorthTranslating("A"))
        #expect(!CameraTextTranslator.isWorthTranslating("123"))
    }

    @Test("Las líneas en chino se unen sin espacios, y en inglés con espacios")
    func joining() {
        #expect(CameraTextTranslator.joinLines("今天\n很好") == "今天很好")
        #expect(CameraTextTranslator.joinLines("Hello\nworld") == "Hello world")
    }
}
