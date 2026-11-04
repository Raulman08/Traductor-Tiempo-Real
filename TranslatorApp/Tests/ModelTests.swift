import AVFoundation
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
            direction: .mineToOther,
            speaker: .me
        )
        #expect(exchange.mine == "Por ahora está yendo bien")
        #expect(exchange.foreign == "So far it's going well")
        #expect(exchange.original == "Por ahora está yendo bien")
        #expect(exchange.translation == "So far it's going well")
    }

    @Test("Corregir a mano cambia el texto, quita las palabras dudosas y la marca como editada")
    func manualEdit() {
        var exchange = ConversationExchange(original: "Hello Rahul", translation: "Hola Rahul", direction: .otherToMine, speaker: .other)
        exchange.uncertainWords = ["Rahul"]
        exchange.update(original: "Hello Raul", translation: "Hola Raul")
        #expect(exchange.foreign == "Hello Raul")
        #expect(exchange.mine == "Hola Raul")
        #expect(exchange.uncertainWords.isEmpty)
        #expect(exchange.isEdited)
    }

    /// Si esto fallara, al abrir la app desaparecerían TODAS las conversaciones guardadas.
    @Test("Lee las conversaciones guardadas con versiones antiguas (sin sentido ni quién habla)")
    func decodesOldSavedFormat() throws {
        let json = #"[{"id":"9F1C2B7E-3A4D-4B5C-8D6E-1F2A3B4C5D6E","english":"Hello","spanish":"Hola"}]"#
        let exchanges = try JSONDecoder().decode([ConversationExchange].self, from: Data(json.utf8))
        #expect(exchanges.count == 1)
        #expect(exchanges[0].direction == .otherToMine)
        #expect(exchanges[0].foreign == "Hello")
        #expect(exchanges[0].language == .english)
        #expect(exchanges[0].speaker == .other)
        #expect(exchanges[0].uncertainWords.isEmpty)
        #expect(!exchanges[0].isEdited)
    }

    @Test("Guardar y volver a leer deja la frase igual")
    func roundTrip() throws {
        var exchange = ConversationExchange(original: "谢谢", translation: "Gracias", direction: .otherToMine, speaker: .other, language: ConversationLanguage(identifier: "zh-CN"))
        exchange.uncertainWords = ["Gracias"]
        let decoded = try JSONDecoder().decode(ConversationExchange.self, from: JSONEncoder().encode(exchange))
        #expect(decoded == exchange)
        #expect(decoded.language.identifier == "zh-CN")
    }

    @Test("Se sigue guardando con el nombre antiguo (\"english\"), para que una versión anterior de la app pueda leerlo")
    func keepsOldFieldName() throws {
        let exchange = ConversationExchange(original: "Hello", translation: "Hola", direction: .otherToMine, speaker: .other, language: .english)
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
    private let both: [TranslationDirection] = [.otherToMine, .mineToOther]

    // Comparan con el inglés: si en el iPhone de pruebas hay otro idioma elegido, se saltan.
    @Test("Una frase clara en inglés se traduce como inglés")
    func clearEnglish() throws {
        guard #available(iOS 26.0, *), ConversationLanguage.current.isEnglish, ConversationLanguage.mine.languageCode == "es" else { return }
        #expect(SpeechAnalyzerEngine.writtenLanguage(of: "Thanks for asking, how are you today?", among: both) == .otherToMine)
    }

    @Test("Una frase clara en español se traduce como español")
    func clearSpanish() throws {
        guard #available(iOS 26.0, *), ConversationLanguage.current.isEnglish, ConversationLanguage.mine.languageCode == "es" else { return }
        #expect(SpeechAnalyzerEngine.writtenLanguage(of: "Por ahora está yendo bien, gracias", among: both) == .mineToOther)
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
struct ConversationLanguageTests {
    @Test("Inglés: traducción sin región, voz con región, EN en la cabecera")
    func english() {
        let english = ConversationLanguage.english
        #expect(english.translationLanguage == Locale.Language(identifier: "en"))
        #expect(english.shortName == "EN")
        #expect(english.isEnglish)
        // En el idioma de la interfaz (el del iPhone o simulador de pruebas).
        #expect(english.name == Locale.current.localizedString(forLanguageCode: "en"))
    }

    @Test("Chino: simplificado en China, tradicional en Taiwán y Hong Kong")
    func chineseScripts() {
        let mainland = ConversationLanguage(identifier: "zh-CN")
        let taiwan = ConversationLanguage(identifier: "zh-TW")
        let hongKong = ConversationLanguage(identifier: "zh-HK")
        #expect(mainland.translationLanguage == Locale.Language(identifier: "zh-Hans"))
        #expect(taiwan.translationLanguage == Locale.Language(identifier: "zh-Hant"))
        #expect(hongKong.translationLanguage == Locale.Language(identifier: "zh-Hant"))
        #expect(mainland.nlLanguage == .simplifiedChinese)
        #expect(taiwan.nlLanguage == .traditionalChinese)
        #expect(mainland.shortName == "ZH")
    }

    @Test("Nombre para la pantalla, en el idioma de la interfaz")
    func displayName() {
        let french = ConversationLanguage(identifier: "fr-FR")
        #expect(french.name == Locale.current.localizedString(forLanguageCode: "fr"))
        #expect(french.displayName.first?.isUppercase == true)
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

@Suite("Idiomas libres")
struct FreeLanguagesTests {
    @Test("Las frases de antes del 01/11/2026 se leen con el idioma del usuario en español")
    func oldExchangeIsSpanish() throws {
        let json = #"[{"id":"9F1C2B7E-3A4D-4B5C-8D6E-1F2A3B4C5D6E","english":"Hello","spanish":"Hola","language":"en-US"}]"#
        let exchanges = try JSONDecoder().decode([ConversationExchange].self, from: Data(json.utf8))
        #expect(exchanges[0].mine == "Hola")
        #expect(exchanges[0].myLanguage == .spanish)
    }

    @Test("Una frase francés ↔ alemán se guarda con los dos idiomas, con los nombres de campo de siempre")
    func anyPair() throws {
        let exchange = ConversationExchange(
            original: "Bonjour",
            translation: "Hallo",
            direction: .otherToMine,
            speaker: .other,
            language: ConversationLanguage(identifier: "fr-FR"),
            myLanguage: ConversationLanguage(identifier: "de-DE")
        )
        let data = try JSONEncoder().encode(exchange)
        let json = String(decoding: data, as: UTF8.self)
        #expect(json.contains("\"spanish\":\"Hallo\""))
        let decoded = try JSONDecoder().decode(ConversationExchange.self, from: data)
        #expect(decoded.myLanguage.identifier == "de-DE")
        #expect(decoded.originalLanguageName == ConversationLanguage(identifier: "fr-FR").name)
        #expect(decoded.translationLanguageName == ConversationLanguage(identifier: "de-DE").name)
    }
}

@Suite("Idiomas que Apple no tiene")
struct ExternalLanguageTests {
    private let tagalog = ConversationLanguage(identifier: "tl-PH")

    @Test("El tagalo va por las piezas externas y no tiene voz")
    func tagalogIsExternal() {
        #expect(tagalog.isExternal)
        #expect(!tagalog.hasVoice)
        // iOS lo convierte en "fil"; ML Kit y Whisper necesitan "tl".
        #expect(tagalog.modelLanguageCode == "tl")
        #expect(tagalog.shortName == "TL")
        #expect(ConversationLanguage(identifier: "tl").isExternal)
        #expect(ConversationLanguage.externalLanguages.contains(tagalog))
    }

    @Test("Los idiomas de Apple no cambian")
    func appleLanguagesUnchanged() {
        #expect(!ConversationLanguage.english.isExternal)
        #expect(ConversationLanguage.spanish.hasVoice)
        #expect(!ConversationLanguage(identifier: "zh-CN").isExternal)
    }
}

@Suite("Frases de Whisper")
struct PhraseAudioCollectorTests {
    /// 1600 muestras por trozo = 0,1 s a 16 kHz.
    private static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    private static func chunk(amplitude: Float) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600)!
        buffer.frameLength = 1600
        for index in 0..<1600 {
            buffer.floatChannelData![0][index] = amplitude * sin(Float(index) * 0.1)
        }
        return buffer
    }

    @Test("Tras voz y luego silencio entrega una frase; el silencio solo, ninguna")
    func closesAfterSilence() async {
        let phrases = await withCheckedContinuation { (continuation: CheckedContinuation<[PhraseAudioCollector.Phrase], Never>) in
            let collector = PhraseAudioCollector { phrase in
                continuation.resume(returning: [phrase])
            }
            for _ in 0..<10 { collector.submit(Self.chunk(amplitude: 0)) }
            for _ in 0..<10 { collector.submit(Self.chunk(amplitude: 0.3)) }
            for _ in 0..<12 { collector.submit(Self.chunk(amplitude: 0)) }
        }
        #expect(phrases.count == 1)
        #expect(phrases[0].samples.count > 16_000)
    }

    @Test("Con ruido de fondo por encima del umbral inicial, la frase también se cierra al callarse")
    func closesOverBackgroundNoise() async {
        let phrases = await withCheckedContinuation { (continuation: CheckedContinuation<[PhraseAudioCollector.Phrase], Never>) in
            let collector = PhraseAudioCollector { phrase in
                continuation.resume(returning: [phrase])
            }
            // Ruido: unos -43 dB, por encima del umbral inicial (-48 dB). Voz: unos -13 dB.
            for _ in 0..<10 { collector.submit(Self.chunk(amplitude: 0.3)) }
            for _ in 0..<12 { collector.submit(Self.chunk(amplitude: 0.01)) }
        }
        #expect(phrases.count == 1)
        #expect(phrases[0].samples.count < 16_000 * 5)
    }
}
