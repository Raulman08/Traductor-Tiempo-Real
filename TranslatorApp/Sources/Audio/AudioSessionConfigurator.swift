import AVFoundation

/// Configures the shared `AVAudioSession` so capture always comes from the iPhone's built-in
/// microphone, even when Bluetooth headphones are connected, and so audio keeps playing with
/// the screen locked.
///
/// iOS prefers a connected Bluetooth input by default. If capture used the headphones' mic, it
/// would pick up the user's own voice instead of the other person's — see docs/LIMITATIONS.md.
enum AudioSessionConfigurator {
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .default,
            options: [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker]
        )
        try session.setActive(true)
        try preferBuiltInMicrophone(on: session)
    }

    /// Libera el micrófono/altavoz para otras apps al parar una sesión, en vez de dejar la
    /// sesión de audio activa indefinidamente entre sesiones. `try?`: fallar aquí no debe
    /// impedir que la app se detenga con normalidad.
    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func preferBuiltInMicrophone(on session: AVAudioSession) throws {
        guard let builtInMic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) else {
            throw AudioSessionError.builtInMicUnavailable
        }
        try session.setPreferredInput(builtInMic)
    }
}

enum AudioSessionError: Error {
    case builtInMicUnavailable
}
