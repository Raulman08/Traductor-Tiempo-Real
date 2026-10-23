import Foundation
import Testing
@testable import TranslatorApp

@Suite("Frases de la conversación")
struct ConversationExchangeTests {
    @Test("Lo dicho en español por el usuario queda como original y el inglés como traducción")
    func spanishOriginal() {
        let exchange = ConversationExchange(
            original: "Por ahora está yendo bien",
            translation: "So far it's going well",
            direction: .spanishToEnglish,
            speaker: .me
        )
        #expect(exchange.spanish == "Por ahora está yendo bien")
        #expect(exchange.english == "So far it's going well")
        #expect(exchange.original == "Por ahora está yendo bien")
        #expect(exchange.translation == "So far it's going well")
    }

    @Test("Corregir a mano cambia el texto, quita las palabras dudosas y la marca como editada")
    func manualEdit() {
        var exchange = ConversationExchange(original: "Hello Rahul", translation: "Hola Rahul", direction: .englishToSpanish, speaker: .other)
        exchange.uncertainWords = ["Rahul"]
        exchange.update(original: "Hello Raul", translation: "Hola Raul")
        #expect(exchange.english == "Hello Raul")
        #expect(exchange.spanish == "Hola Raul")
        #expect(exchange.uncertainWords.isEmpty)
        #expect(exchange.isEdited)
    }

    /// Si esto fallara, al abrir la app desaparecerían TODAS las conversaciones guardadas.
    @Test("Lee las conversaciones guardadas con versiones antiguas (sin sentido ni quién habla)")
    func decodesOldSavedFormat() throws {
        let json = #"[{"id":"9F1C2B7E-3A4D-4B5C-8D6E-1F2A3B4C5D6E","english":"Hello","spanish":"Hola"}]"#
        let exchanges = try JSONDecoder().decode([ConversationExchange].self, from: Data(json.utf8))
        #expect(exchanges.count == 1)
        #expect(exchanges[0].direction == .englishToSpanish)
        #expect(exchanges[0].speaker == .other)
        #expect(exchanges[0].uncertainWords.isEmpty)
        #expect(!exchanges[0].isEdited)
    }

    @Test("Guardar y volver a leer deja la frase igual")
    func roundTrip() throws {
        var exchange = ConversationExchange(original: "Gracias", translation: "Thanks", direction: .spanishToEnglish, speaker: .me)
        exchange.uncertainWords = ["Gracias"]
        let decoded = try JSONDecoder().decode(ConversationExchange.self, from: JSONEncoder().encode(exchange))
        #expect(decoded == exchange)
    }
}

@Suite("Detalles técnicos")
@MainActor
struct LatencyRecorderTests {
    @Test("Media y peor caso del retraso percibido")
    func averageAndWorst() {
        let recorder = LatencyRecorder()
        #expect(recorder.averagePerceivedDelay == nil)
        recorder.recordPerceivedDelay(.milliseconds(1000))
        recorder.recordPerceivedDelay(.milliseconds(2800))
        recorder.recordPerceivedDelay(.milliseconds(600))
        #expect(recorder.averagePerceivedDelay == .milliseconds(4400) / 3)
        #expect(recorder.worstPerceivedDelay == .milliseconds(2800))
        #expect(recorder.lastPerceivedDelay == .milliseconds(600))
        recorder.reset()
        #expect(recorder.perceivedDelays.isEmpty)
    }
}

@Suite("Detectar idioma: idioma del texto")
struct WrittenLanguageTests {
    private let both: [TranslationDirection] = [.englishToSpanish, .spanishToEnglish]

    @Test("Una frase clara en inglés se traduce como inglés")
    func clearEnglish() throws {
        guard #available(iOS 26.0, *) else { return }
        #expect(SpeechAnalyzerEngine.writtenLanguage(of: "Thanks for asking, how are you today?", among: both) == .englishToSpanish)
    }

    @Test("Una frase clara en español se traduce como español")
    func clearSpanish() throws {
        guard #available(iOS 26.0, *) else { return }
        #expect(SpeechAnalyzerEngine.writtenLanguage(of: "Por ahora está yendo bien, gracias", among: both) == .spanishToEnglish)
    }

    @Test("Con una sola palabra no decide (no es fiable)")
    func singleWordUndecided() throws {
        guard #available(iOS 26.0, *) else { return }
        #expect(SpeechAnalyzerEngine.writtenLanguage(of: "Okay", among: both) == nil)
    }
}
