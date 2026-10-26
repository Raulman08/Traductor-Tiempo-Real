import Foundation
import NaturalLanguage
import Testing
@testable import TranslatorApp

@Suite("Frases de la conversación")
struct ConversationExchangeTests {
    @Test("Lo dicho en español por el usuario queda como original y el inglés como traducción")
    func spanishOriginal() {
        let exchange = ConversationExchange(
            original: "Por ahora está yendo bien",
            translation: "So far it's going well",
            direction: .spanishToForeign,
            speaker: .me
        )
        #expect(exchange.spanish == "Por ahora está yendo bien")
        #expect(exchange.foreign == "So far it's going well")
        #expect(exchange.original == "Por ahora está yendo bien")
        #expect(exchange.translation == "So far it's going well")
    }

    @Test("Corregir a mano cambia el texto, quita las palabras dudosas y la marca como editada")
    func manualEdit() {
        var exchange = ConversationExchange(original: "Hello Rahul", translation: "Hola Rahul", direction: .foreignToSpanish, speaker: .other)
        exchange.uncertainWords = ["Rahul"]
        exchange.update(original: "Hello Raul", translation: "Hola Raul")
        #expect(exchange.foreign == "Hello Raul")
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
        #expect(exchanges[0].direction == .foreignToSpanish)
        #expect(exchanges[0].foreign == "Hello")
        #expect(exchanges[0].language == .english)
        #expect(exchanges[0].speaker == .other)
        #expect(exchanges[0].uncertainWords.isEmpty)
        #expect(!exchanges[0].isEdited)
    }

    @Test("Guardar y volver a leer deja la frase igual")
    func roundTrip() throws {
        var exchange = ConversationExchange(original: "谢谢", translation: "Gracias", direction: .foreignToSpanish, speaker: .other, language: ForeignLanguage(identifier: "zh-CN"))
        exchange.uncertainWords = ["Gracias"]
        let decoded = try JSONDecoder().decode(ConversationExchange.self, from: JSONEncoder().encode(exchange))
        #expect(decoded == exchange)
        #expect(decoded.language.identifier == "zh-CN")
    }

    @Test("Se sigue guardando con el nombre antiguo (\"english\"), para que una versión anterior de la app pueda leerlo")
    func keepsOldFieldName() throws {
        let exchange = ConversationExchange(original: "Hello", translation: "Hola", direction: .foreignToSpanish, speaker: .other, language: .english)
        let json = String(decoding: try JSONEncoder().encode(exchange), as: UTF8.self)
        #expect(json.contains("\"english\":\"Hello\""))
        #expect(json.contains("\"direction\":\"englishToSpanish\""))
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
    private let both: [TranslationDirection] = [.foreignToSpanish, .spanishToForeign]

    // Comparan con el inglés: si en el iPhone de pruebas hay otro idioma elegido, se saltan.
    @Test("Una frase clara en inglés se traduce como inglés")
    func clearEnglish() throws {
        guard #available(iOS 26.0, *), ForeignLanguage.current.isEnglish else { return }
        #expect(SpeechAnalyzerEngine.writtenLanguage(of: "Thanks for asking, how are you today?", among: both) == .foreignToSpanish)
    }

    @Test("Una frase clara en español se traduce como español")
    func clearSpanish() throws {
        guard #available(iOS 26.0, *), ForeignLanguage.current.isEnglish else { return }
        #expect(SpeechAnalyzerEngine.writtenLanguage(of: "Por ahora está yendo bien, gracias", among: both) == .spanishToForeign)
    }

    @Test("Con una sola palabra no decide (no es fiable)")
    func singleWordUndecided() throws {
        guard #available(iOS 26.0, *) else { return }
        #expect(SpeechAnalyzerEngine.writtenLanguage(of: "Okay", among: both) == nil)
    }

    @Test("Cuenta palabras también sin espacios (chino)")
    func wordsWithoutSpaces() throws {
        guard #available(iOS 26.0, *) else { return }
        #expect(SpeechAnalyzerEngine.wordCount("我今天很好") >= 2)
        #expect(SpeechAnalyzerEngine.wordCount("Thanks for asking") == 3)
    }
}

@Suite("Idioma de la otra persona")
struct ForeignLanguageTests {
    @Test("Inglés: traducción sin región, voz con región, EN en la cabecera")
    func english() {
        let english = ForeignLanguage.english
        #expect(english.translationLanguage == Locale.Language(identifier: "en"))
        #expect(english.shortName == "EN")
        #expect(english.isEnglish)
        #expect(english.name == "inglés")
    }

    @Test("Chino: simplificado en China, tradicional en Taiwán y Hong Kong")
    func chineseScripts() {
        let mainland = ForeignLanguage(identifier: "zh-CN")
        let taiwan = ForeignLanguage(identifier: "zh-TW")
        let hongKong = ForeignLanguage(identifier: "zh-HK")
        #expect(mainland.translationLanguage == Locale.Language(identifier: "zh-Hans"))
        #expect(taiwan.translationLanguage == Locale.Language(identifier: "zh-Hant"))
        #expect(hongKong.translationLanguage == Locale.Language(identifier: "zh-Hant"))
        #expect(mainland.nlLanguage == .simplifiedChinese)
        #expect(taiwan.nlLanguage == .traditionalChinese)
        #expect(mainland.shortName == "ZH")
    }

    @Test("Nombre en español para la pantalla")
    func displayName() {
        #expect(ForeignLanguage(identifier: "fr-FR").displayName.hasPrefix("Francés"))
        #expect(ForeignLanguage(identifier: "fr-FR").name == "francés")
    }
}

@Suite("Glosario")
struct GlossaryTests {
    @Test("Corrige un nombre a una letra de diferencia, conservando los signos")
    func correctsName() {
        #expect(GlossaryStore.corrected("Hello Rahul, how are you?", terms: ["Raul"]) == "Hello Raul, how are you?")
    }

    @Test("No toca palabras normales en minúscula ni nombres distintos")
    func leavesOthers() {
        #expect(GlossaryStore.corrected("I need water", terms: ["Walter"]) == "I need water")
        #expect(GlossaryStore.corrected("Hi Mark", terms: ["Marta"]) == "Hi Mark")
        #expect(GlossaryStore.corrected("Hola Raul", terms: ["Raul"]) == "Hola Raul")
    }
}
