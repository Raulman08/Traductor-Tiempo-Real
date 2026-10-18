import AVFoundation

/// Captures microphone audio and republishes each buffer through `onBuffer`.
///
/// Always paired with `AudioSessionConfigurator.activate()` first, so the input node reads from
/// the iPhone's built-in microphone rather than connected headphones.
///
/// Not main-actor isolated on purpose: `AVAudioEngine`'s tap callback fires on a real-time audio
/// thread supplied by the system, not on the main thread. Callers that need to touch
/// main-actor state from `onBuffer` must hop explicitly (e.g. `Task { @MainActor in … } `) and
/// must not keep using the buffer afterwards — see docs/ARCHITECTURE.md.
nonisolated final class AudioCaptureManager {
    private let engine = AVAudioEngine()
    private(set) var isCapturing = false

    /// Fires on a real-time audio thread, once per captured buffer.
    var onBuffer: ((AVAudioPCMBuffer, AVAudioTime) -> Void)?

    @discardableResult
    func start() throws -> AVAudioFormat {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard !isCapturing else { return format }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, time in
            self?.onBuffer?(buffer, time)
        }
        engine.prepare()
        try engine.start()
        isCapturing = true
        return format
    }

    func stop() {
        guard isCapturing else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isCapturing = false
    }
}
