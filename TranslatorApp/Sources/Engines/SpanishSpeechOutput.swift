import AVFoundation

/// La mitad "de salida" común a los motores que reconocen el inglés en el iPhone
/// (`OnDeviceEngine` con `SFSpeechRecognizer`, `SpeechAnalyzerEngine` con `SpeechAnalyzer`):
/// recibe una frase en inglés ya cerrada, la traduce (framework Translation, vía
/// `TranslationBridge`) y la sintetiza en español, emitiendo los eventos de traducción, audio y
/// latencia. Lo único que cambia entre esos motores es cómo se reconoce y se trocea el inglés.
@MainActor
final class SpanishSpeechOutput {
    /// `nonisolated(unsafe)`: `AsyncStream.Continuation.yield(_:)` está documentado como seguro
    /// desde cualquier hilo — lo usa `synthesize(_:phraseEndedAt:)` desde el hilo de
    /// AVSpeechSynthesizer.
    private nonisolated(unsafe) let continuation: AsyncStream<TranslationEngineEvent>.Continuation

    /// `write(_:toBufferCallback:)` invoca el callback desde un hilo interno de AVSpeechSynthesis,
    /// no el main actor, de ahí `nonisolated(unsafe)` para poder usarlo desde el método
    /// `nonisolated` que registra ese callback.
    private nonisolated(unsafe) let synthesizer = AVSpeechSynthesizer()

    init(continuation: AsyncStream<TranslationEngineEvent>.Continuation) {
        self.continuation = continuation
    }

    /// No se cancela la frase anterior: se encolan en orden (la `Task` hereda el main actor, así
    /// que las peticiones llegan a `TranslationBridge` en el orden en que se cerraron las frases,
    /// y `AVSpeechSynthesizer` habla una detrás de otra). Así se oye todo lo dicho aunque vaya con
    /// algo de retraso, en vez de perder frases intermedias cuando se habla sin pausas largas.
    func translateAndSpeak(_ text: String, phraseEndedAt: ContinuousClock.Instant) {
        Task {
            do {
                let translateStart = ContinuousClock.now
                let translated = try await TranslationBridge.shared.translate(text)
                continuation.yield(.stageLatency(.translation, translateStart.duration(to: .now)))
                continuation.yield(.translatedText(source: text, target: translated))
                synthesize(translated, phraseEndedAt: phraseEndedAt)
            } catch {
                continuation.yield(.failure(.translationFailed(error.localizedDescription)))
            }
        }
    }

    /// `nonisolated` para que el cierre que recibe cada buffer no se infiera aislado al main
    /// actor: ese cierre lo invoca `AVSpeechSynthesizer` desde un hilo interno propio.
    nonisolated private func synthesize(_ text: String, phraseEndedAt: ContinuousClock.Instant) {
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestSpanishVoice
        let continuation = continuation
        let synthesisStart = ContinuousClock.now
        var reportedFirstBuffer = false
        synthesizer.write(utterance) { buffer in
            guard let pcmBuffer = buffer as? AVAudioPCMBuffer, pcmBuffer.frameLength > 0 else { return }
            let isFirstBuffer = !reportedFirstBuffer
            if isFirstBuffer {
                reportedFirstBuffer = true
                continuation.yield(.stageLatency(.speechSynthesis, synthesisStart.duration(to: .now)))
            }
            continuation.yield(.synthesizedAudio(pcmBuffer, phraseEndedAt: isFirstBuffer ? phraseEndedAt : nil))
        }
    }

    /// `AVSpeechSynthesisVoice(language:)` coge una voz "default" (la de peor calidad) aunque el
    /// usuario ya se haya descargado una "enhanced"/"premium" en Ajustes. Busca entre las voces
    /// en español instaladas y se queda con la de mejor calidad disponible.
    private nonisolated(unsafe) static let bestSpanishVoice: AVSpeechSynthesisVoice? = {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("es") }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "es-ES")
    }()
}

/// Cuánto esperar sin texto nuevo antes de dar una frase por cerrada, según cómo termina. Lo
/// comparten los dos motores de reconocimiento — ver docs/MEJORAS.md §3.
enum PhrasePause {
    /// Pausa sin palabras nuevas tras la que se da la frase por cerrada (respaldo).
    static let silence: Duration = .milliseconds(700)
    /// Pausa más corta cuando el reconocedor ya ha puesto interrogación o exclamación al final:
    /// la frase casi seguro ha terminado. No es cero porque el reconocedor a veces pone
    /// puntuación provisional y la quita al oír la palabra siguiente — si llega texto nuevo en
    /// este margen, se vuelve a esperar.
    static let question: Duration = .milliseconds(250)
    /// Con punto hace falta más margen: el reconocedor pone un punto en cuanto hay una pausa
    /// para pensar a mitad de frase ("I have to go to the store… to buy some milk"), y con
    /// 250 ms se cortaba la frase en dos. Probado en dispositivo real (21/10/2026).
    static let period: Duration = .milliseconds(400)
    /// Abreviaturas que terminan en punto sin cerrar la frase ("Mr." Smith).
    private static let abbreviations: Set<String> = ["mr.", "mrs.", "ms.", "dr.", "st.", "jr.", "sr.", "vs."]

    static func before(committing text: String) -> Duration {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return silence }
        if "?!".contains(last) { return question }
        guard last == "." else { return silence }
        let lastWord = trimmed.split(separator: " ").last.map { $0.lowercased() } ?? ""
        return abbreviations.contains(lastWord) ? silence : period
    }
}
