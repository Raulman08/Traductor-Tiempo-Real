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
    /// Plan B del altavoz forzado: categoría sin Bluetooth mientras se responde (si el override
    /// no basta para sacar el audio por el altavoz).
    private nonisolated(unsafe) static var isBluetoothOffForSpeaker = false
    private static let speakerOnlyOptions: AVAudioSession.CategoryOptions = [.defaultToSpeaker]

    /// Las opciones que tocan ahora: las normales, o sin Bluetooth durante el plan B.
    private static var desiredOptions: AVAudioSession.CategoryOptions {
        isBluetoothOffForSpeaker ? speakerOnlyOptions : categoryOptions
    }

    /// Fuerza (o deja de forzar) el altavoz. Se recuerda: si la sesión se reactiva (llamada,
    /// cambio de ruta), `activateNow()` lo vuelve a aplicar.
    static func setForceSpeaker(_ enabled: Bool) {
        queue.async {
            forceSpeaker = enabled
            applySpeakerOverride(on: AVAudioSession.sharedInstance())
        }
    }

    /// Mientras se fuerza el altavoz, se vuelve a aplicar SIEMPRE (no solo la primera vez): al
    /// reactivar la sesión y volver a elegir el micro integrado, iOS podía mandar la salida al
    /// auricular de llamadas (sonaba bajito, "como una llamada sin altavoz") y, como ya constaba
    /// como forzado, no se volvía a forzar (bug 22/10/2026).
    private static func applySpeakerOverride(on session: AVAudioSession) {
        if forceSpeaker {
            try? session.overrideOutputAudioPort(.speaker)
            isSpeakerOverridden = true
            // Plan B: si aun así no sale por el altavoz (algunos auriculares Bluetooth retienen
            // la salida), quitar el Bluetooth de la categoría mientras dure la respuesta.
            if !isOutputOnSpeaker(session) && !isBluetoothOffForSpeaker {
                isBluetoothOffForSpeaker = true
                try? session.setCategory(.playAndRecord, mode: .default, options: speakerOnlyOptions)
                try? session.overrideOutputAudioPort(.speaker)
            }
            print("[Traductor] Altavoz forzado; salida: \(outputDescription(session))")
        } else {
            if isBluetoothOffForSpeaker {
                isBluetoothOffForSpeaker = false
                try? session.setCategory(.playAndRecord, mode: .default, options: categoryOptions)
            }
            if isSpeakerOverridden {
                try? session.overrideOutputAudioPort(.none)
                isSpeakerOverridden = false
                print("[Traductor] Altavoz ya no forzado; salida: \(outputDescription(session))")
            }
        }
    }

    private static func isOutputOnSpeaker(_ session: AVAudioSession) -> Bool {
        session.currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
    }

    private static func outputDescription(_ session: AVAudioSession) -> String {
        session.currentRoute.outputs.map(\.portName).joined(separator: ", ")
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
        if session.category != .playAndRecord || session.mode != .default || session.categoryOptions != desiredOptions {
            try session.setCategory(.playAndRecord, mode: .default, options: desiredOptions)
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
