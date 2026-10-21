import AVFoundation
import Dispatch

/// Configures the shared `AVAudioSession` so capture always comes from the iPhone's built-in
/// microphone, even when Bluetooth headphones are connected, and so audio keeps playing with
/// the screen locked.
///
/// iOS prefers a connected Bluetooth input by default. If capture used the headphones' mic, it
/// would pick up the user's own voice instead of the other person's — see docs/LIMITATIONS.md.
///
/// Activar y desactivar la sesión puede tardar (habla con el demonio de audio del sistema), e iOS
/// avisa en la consola de que hacerlo en el hilo principal puede trabar la interfaz
/// ("This method can lead to UI unresponsiveness if called on the main thread"). Por eso se hace
/// en una cola serie propia: fuera del hilo principal, pero siempre en el orden en que se pidió
/// (un "parar" seguido enseguida de "iniciar" nunca desactiva la sesión recién activada).
nonisolated enum AudioSessionConfigurator {
    private static let queue = DispatchQueue(label: "com.example.traductor.audio-session", qos: .userInitiated)

    static func activate() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try activateNow()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Libera el micrófono/altavoz para otras apps al parar una sesión, en vez de dejar la
    /// sesión de audio activa indefinidamente entre sesiones. `try?`: fallar aquí no debe
    /// impedir que la app se detenga con normalidad. No espera a terminar: la cola serie
    /// garantiza que un `activate()` posterior se ejecute después.
    static func deactivate() {
        queue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private static func activateNow() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .default,
            options: [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker]
        )
        try session.setActive(true)
        try preferBuiltInMicrophone(on: session)
    }

    private static func preferBuiltInMicrophone(on session: AVAudioSession) throws {
        guard let builtInMic = session.availableInputs?.first(where: { $0.portType == .builtInMic }) else {
            throw AudioSessionError.builtInMicUnavailable
        }
        try session.setPreferredInput(builtInMic)
    }
}

nonisolated enum AudioSessionError: Error {
    case builtInMicUnavailable
}
