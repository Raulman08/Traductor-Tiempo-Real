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
    func submit(_ buffer: AVAudioPCMBuffer) async

    /// Pipeline events emitted as audio moves through ASR, translation and TTS.
    var events: AsyncStream<TranslationEngineEvent> { get }
}

/// A single event surfaced by a `TranslationEngine` while processing one session.
enum TranslationEngineEvent {
    case partialTranscript(String)
    case finalTranscript(String)
    case translatedText(String)
    case synthesizedAudio(AVAudioPCMBuffer)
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
    case audioOutput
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
