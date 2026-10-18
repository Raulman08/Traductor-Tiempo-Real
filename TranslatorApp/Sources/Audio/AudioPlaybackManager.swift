import AVFoundation

/// Schedules synthesized audio buffers for playback through the current audio route — the
/// connected Bluetooth headphones, or the speaker if none are connected.
///
/// Common to every `TranslationEngine`: whichever engine produces the translated audio, it
/// hands this manager a plain `AVAudioPCMBuffer`, so switching engines never touches playback.
nonisolated final class AudioPlaybackManager {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private(set) var isRunning = false

    func start(format: AVAudioFormat) throws {
        guard !isRunning else { return }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
        player.play()
        isRunning = true
    }

    func enqueue(_ buffer: AVAudioPCMBuffer) {
        player.scheduleBuffer(buffer)
    }

    func stop() {
        guard isRunning else { return }
        player.stop()
        engine.stop()
        engine.disconnectNodeOutput(player)
        isRunning = false
    }
}
