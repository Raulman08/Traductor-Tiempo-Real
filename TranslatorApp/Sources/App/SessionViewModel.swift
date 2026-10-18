import Foundation
import Observation

/// Orchestrates one translation session: owns the active `TranslationEngine`, the audio capture
/// and playback managers, and the latency breakdown shown in `ContentView`.
///
/// Fase 1 will wire `capture.onBuffer` to `engine.submit(_:)` and consume `engine.events` to
/// call `playback.enqueue(_:)` and `latency.record(_:duration:)`. Both engines are stubs today,
/// so this view model only exercises start/stop and surfaces configuration errors.
@MainActor
@Observable
final class SessionViewModel {
    private(set) var state: SessionState = .idle
    let latency = LatencyRecorder()

    private let engine: any TranslationEngine
    private let capture = AudioCaptureManager()
    private let playback = AudioPlaybackManager()

    init(engine: any TranslationEngine = EngineConfiguration.makeCurrentEngine()) {
        self.engine = engine
    }

    func toggle() {
        switch state {
        case .idle, .error:
            startSession()
        case .listening:
            stopSession()
        }
    }

    private func startSession() {
        state = .listening
        latency.reset()
        do {
            try AudioSessionConfigurator.activate()
            // Fase 0: passthrough directo mic → auriculares, sin pasar por el motor de
            // traducción todavía. `playback` no es main-actor, así que se captura directamente
            // (no vía `self`) para no cruzar el aislamiento de actor desde el hilo de audio en
            // tiempo real.
            let playback = playback
            capture.onBuffer = { buffer, _ in
                playback.enqueue(buffer)
            }
            let format = try capture.start()
            try playback.start(format: format)
        } catch {
            state = .error(error.localizedDescription)
            return
        }
        Task {
            do {
                try await engine.start()
            } catch {
                state = .error(error.localizedDescription)
            }
        }
    }

    private func stopSession() {
        capture.stop()
        playback.stop()
        state = .idle
        Task { await engine.stop() }
    }
}
