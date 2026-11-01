import AVFoundation

/// A pluggable pipeline that turns streamed English speech into synthesized Spanish audio.
///
/// Conforming types own the whole ASR → translation → TTS chain for one session. The rest of
/// the app only talks to this protocol, so swapping `OnDeviceEngine` for `HomeServerEngine` is a
/// one-line change in `EngineConfiguration` — see docs/ENGINES.md.
///
/// Isolated to the main actor for now: this skeleton has no background work yet, so there is
/// nothing to gain from splitting isolation before Fase 1 profiles the real pipeline.
@MainActor
protocol TranslationEngine: AnyObject {
    /// Prepares engine-specific resources (recognizer session, translation session, socket…).
    func start() async throws

    /// Stops the session and releases engine-specific resources.
    func stop() async

    /// Feeds one chunk of microphone audio captured in English.
    ///
    /// `nonisolated` on purpose: called directly from `AudioEngineManager`'s real-time audio
    /// thread (see its doc comment) — hopping to the main actor first would risk the engine
    /// missing its render deadline. Conformers must make their buffer sink safe to call from any
    /// thread (e.g. `nonisolated(unsafe)` on a property that's only ever appended to, like
    /// `SFSpeechAudioBufferRecognitionRequest.append(_:)` already is).
    nonisolated func submit(_ buffer: AVAudioPCMBuffer)

    /// Pipeline events emitted as audio moves through ASR, translation and TTS.
    var events: AsyncStream<TranslationEngineEvent> { get }

    /// "Ya he terminado de hablar": cierra la frase en curso sin esperar la pausa de silencio y
    /// no empieza a escuchar otra. Lo usa "Responder hablando" al soltar el botón.
    func finishSpeaking()

    /// Dejar de reconocer mientras otro motor reconoce ("Responder hablando"): el iPhone solo
    /// permite un reconocimiento de voz activo a la vez.
    func suspendListening()

    /// Volver a escuchar desde cero al terminar "Responder hablando" (mientras tanto el motor no
    /// ha recibido audio).
    func resumeListening()
}

extension TranslationEngine {
    /// Por defecto no hace nada: solo los motores que soportan "Responder hablando" lo necesitan.
    func finishSpeaking() {}
    func suspendListening() {}
    func resumeListening() {}
}

/// A single event surfaced by a `TranslationEngine` while processing one session.
enum TranslationEngineEvent {
    case partialTranscript(String)
    /// En qué idioma va la frase en vivo (con "Detectar idioma": a qué lado del chat se pinta).
    /// Solo llega cuando cambia.
    case liveLanguage(TranslationDirection)
    case finalTranscript(String)
    /// `source`: la frase en inglés que se tradujo. Va emparejada aquí, no reconstruida luego a
    /// partir del transcript en vivo — para cuando llega la traducción, el reconocimiento ya
    /// puede ir por la frase siguiente.
    /// `direction`: en qué sentido se tradujo (con "Detectar idioma" cambia de una frase a otra).
    case translatedText(source: String, target: String, direction: TranslationDirection)
    /// `phraseEndedAt`: cuándo terminó de hablar la persona (última palabra reconocida de la
    /// frase). Solo viene en el PRIMER buffer de cada frase traducida, `nil` en el resto: con él
    /// se mide el retraso percibido (fin de frase → empieza a sonar la traducción).
    /// `direction`: el de la frase a la que pertenece (el inglés de "Detectar idioma" va por el
    /// altavoz, para la otra persona).
    case synthesizedAudio(AVAudioPCMBuffer, phraseEndedAt: ContinuousClock.Instant?, direction: TranslationDirection)
    /// Palabras de la frase `source` que el reconocedor no tenía claras (confianza baja). Puede
    /// llegar antes o después de su `translatedText`: el reconocedor solo da la confianza en el
    /// resultado definitivo, que llega unas décimas después de cerrar la frase. Ver
    /// docs/MEJORAS.md §11.
    case uncertainWords(source: String, words: [String])
    case stageLatency(PipelineStage, Duration)
    case failure(TranslationEngineError)
}

/// Stages measured independently so a latency regression can be attributed to one link in the
/// chain instead of only showing up in the end-to-end number.
enum PipelineStage: String, CaseIterable, Hashable {
    case capture
    case speechRecognition
    case translation
    case speechSynthesis
    /// La voz retenida mientras alguien seguía hablando (`SessionViewModel.playOrHold`; 0 si
    /// sonó sin esperar). La pone `SessionViewModel`, no el motor.
    case voiceHold
    /// Desde que el primer buffer sintetizado está listo hasta que empieza a sonar de verdad:
    /// espera detrás de frases anteriores en cola + latencia de salida (incluido el Bluetooth).
    case audioOutput
}

extension PipelineStage {
    var label: String {
        switch self {
        case .capture: String(localized: "Duración de la frase")
        case .speechRecognition: String(localized: "Pausa hasta cerrar frase")
        case .translation: String(localized: "Traducción")
        case .speechSynthesis: String(localized: "Síntesis de voz")
        case .voiceHold: String(localized: "Espera a que se deje de hablar")
        case .audioOutput: String(localized: "Cola + salida de audio")
        }
    }
}

/// Errors a `TranslationEngine` can surface without crashing the pipeline.
enum TranslationEngineError: Error {
    /// The engine needs setup (e.g. a reachable server) that hasn't happened yet.
    case notConfigured
    case recognitionFailed(String)
    case translationFailed(String)
    case synthesisFailed(String)
    case connectionLost
}

extension TranslationEngineError {
    var message: String {
        switch self {
        case .notConfigured:
            String(localized: "El motor de traducción no está configurado todavía.")
        case .recognitionFailed(let reason), .translationFailed(let reason), .synthesisFailed(let reason):
            reason
        case .connectionLost:
            String(localized: "Se perdió la conexión con el servidor de traducción.")
        }
    }
}
