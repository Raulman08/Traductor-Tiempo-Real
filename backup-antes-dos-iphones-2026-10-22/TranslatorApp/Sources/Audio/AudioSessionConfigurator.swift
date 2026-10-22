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
    private static let categoryOptions: AVAudioSession.CategoryOptions = [
        .allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker,
    ]

    /// Si la salida tiene que ir al altavoz del iPhone aunque haya auriculares ("Responder
    /// hablando": la otra persona tiene que oír la respuesta en inglés). Solo se toca dentro de
    /// `queue` (serie), de ahí `nonisolated(unsafe)`.
    private nonisolated(unsafe) static var forceSpeaker = false
    private nonisolated(unsafe) static var isSpeakerOverridden = false

    /// Fuerza (o deja de forzar) el altavoz. Se recuerda: si la sesión se reactiva (llamada,
    /// cambio de ruta), `activateNow()` lo vuelve a aplicar.
    static func setForceSpeaker(_ enabled: Bool) {
        queue.async {
            forceSpeaker = enabled
            applySpeakerOverride(on: AVAudioSession.sharedInstance())
        }
    }

    private static func applySpeakerOverride(on session: AVAudioSession) {
        guard forceSpeaker != isSpeakerOverridden else { return }
        do {
            try session.overrideOutputAudioPort(forceSpeaker ? .speaker : .none)
            isSpeakerOverridden = forceSpeaker
        } catch {
            // Sin altavoz forzado la respuesta sonará por los auriculares: peor, pero la sesión
            // sigue funcionando.
        }
    }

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
            forceSpeaker = false
            applySpeakerOverride(on: AVAudioSession.sharedInstance())
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private static func activateNow() throws {
        let session = AVAudioSession.sharedInstance()
        // Solo si cambia: volver a fijar la misma categoría puede deshacer el altavoz forzado
        // (y provocar un cambio de ruta que recrea la sesión en bucle).
        if session.category != .playAndRecord || session.mode != .default || session.categoryOptions != categoryOptions {
            try session.setCategory(.playAndRecord, mode: .default, options: categoryOptions)
            isSpeakerOverridden = false
        }
        try session.setActive(true)
        try preferBuiltInMicrophone(on: session)
        applySpeakerOverride(on: session)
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
