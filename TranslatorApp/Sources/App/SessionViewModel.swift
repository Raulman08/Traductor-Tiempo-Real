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
        Task {
            do {
                try AudioSessionConfigurator.activate()
                try await engine.start()
                try capture.start()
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
