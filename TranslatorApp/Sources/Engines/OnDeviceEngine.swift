import AVFoundation

/// Translation engine that runs entirely on the iPhone with Apple's Speech, Translation and
/// AVSpeechSynthesizer frameworks. No network calls, no cost, works offline once the on-device
/// speech model is downloaded.
///
/// Stub for Fase 0 — see docs/ROADMAP.md. Fase 1 wires:
/// - `start()`: request an `SFSpeechRecognizer` session with `requiresOnDeviceRecognition` and
///   `shouldReportPartialResults`, and obtain a `TranslationSession`. The Translation framework
///   only vends a session through SwiftUI's `.translationTask` modifier (verified in
///   docs/DECISIONS.md), so this engine will need a hidden SwiftUI view to bootstrap it.
/// - `submit(_:)`: append the buffer to an `SFSpeechAudioBufferRecognitionRequest`, restarting
///   the request before Apple's ~1 minute buffer-based session cap (docs/LIMITATIONS.md).
/// - translated text goes through `AVSpeechSynthesizer` with an `es-ES`/`es-MX` voice.
@MainActor
final class OnDeviceEngine: TranslationEngine {
    let events: AsyncStream<TranslationEngineEvent>
    private let continuation: AsyncStream<TranslationEngineEvent>.Continuation

    init() {
        (events, continuation) = AsyncStream.makeStream()
    }

    func start() async throws {
        // TODO(Fase 1): arrancar SFSpeechRecognizer + TranslationSession + AVSpeechSynthesizer.
    }

    func stop() async {
        // TODO(Fase 1): cancelar la tarea de reconocimiento y cerrar la sesión de traducción.
        // `continuation` se mantiene abierta entre sesiones: start()/stop() pueden alternarse
        // varias veces sin invalidar `events`. Solo se cierra en deinit.
    }

    deinit {
        continuation.finish()
    }

    func submit(_ buffer: AVAudioPCMBuffer) async {
        // TODO(Fase 1): reenviar el buffer a SFSpeechAudioBufferRecognitionRequest.
    }
}
