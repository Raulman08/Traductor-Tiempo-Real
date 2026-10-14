import Foundation
import Observation

/// Records how long each `PipelineStage` took for the current utterance, so the UI can show a
/// per-stage breakdown instead of only the end-to-end delay. Fase 1 will call `record(_:duration:)`
/// from the `TranslationEngine.events` stream as each stage completes.
@MainActor
@Observable
final class LatencyRecorder {
    private(set) var lastDurations: [PipelineStage: Duration] = [:]
    private(set) var totalDuration: Duration = .zero

    func record(_ stage: PipelineStage, duration: Duration) {
        lastDurations[stage] = duration
        totalDuration = lastDurations.values.reduce(Duration.zero, +)
    }

    func reset() {
        lastDurations.removeAll()
        totalDuration = .zero
    }
}
