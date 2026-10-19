import Foundation
import Observation

/// Orchestrates one translation session: owns the active `TranslationEngine`, the audio capture
/// and playback managers, and the latency breakdown shown in `ContentView`.
@MainActor
@Observable
final class SessionViewModel {
    private(set) var state: SessionState = .idle
    private(set) var transcript: String = ""
    private(set) var translation: String = ""
    private(set) var lastError: String?
    private(set) var isTranslating = false
    /// Traducciones anteriores de esta sesión, más reciente primero. `translation` sigue siendo
    /// la actual/protagonista; esto es solo para repasar lo dicho antes, acotado a las últimas
    /// `maxHistory` para no crecer sin límite en una conversación larga.
    private(set) var history: [String] = []
    private static let maxHistory = 5
    let latency = LatencyRecorder()

    // Motor, captura y reproducción se crean de cero en cada `startSession()` (no se reutilizan
    // entre sesiones): tanto `SFSpeechRecognizer` como `AVAudioEngine` se han mostrado poco
    // fiables si se reutiliza la misma instancia a través de varios ciclos parar/iniciar — a
    // veces la sesión se queda en "Escuchando" sin que el micrófono ni el reconocimiento lleguen
    // a reactivarse de verdad. Recrearlos todos de cero es la misma solución que ya funcionó
    // para `SFSpeechRecognizer`, aplicada de forma consistente al resto de la pila.
    private let makeEngine: @MainActor () -> any TranslationEngine
    private var engine: (any TranslationEngine)?
    private var capture: AudioCaptureManager?
    private var playback: AudioPlaybackManager?
    private var eventsTask: Task<Void, Never>?
    private var playbackStarted = false

    init(makeEngine: @escaping @MainActor () -> any TranslationEngine = EngineConfiguration.makeCurrentEngine) {
        self.makeEngine = makeEngine
    }

    /// Llamado desde `ContentView` en cuanto se abre la pantalla, si el usuario deniega el
    /// permiso de micrófono. Avisa de inmediato en vez de dejar que falle más adelante de forma
    /// menos clara al pulsar "Iniciar".
    func reportMicrophonePermissionDenied() {
        guard case .idle = state else { return }
        state = .error("Permiso de micrófono denegado. Actívalo en Ajustes → Privacidad → Micrófono.")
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
        transcript = ""
        translation = ""
        lastError = nil
        isTranslating = false
        history = []
        latency.reset()
        playbackStarted = false
        let engine = makeEngine()
        self.engine = engine
        let capture = AudioCaptureManager()
        let playback = AudioPlaybackManager()
        self.capture = capture
        self.playback = playback
        do {
            try AudioSessionConfigurator.activate()
            // `engine.submit` no es main-actor, así que se captura directamente (no vía `self`)
            // para no cruzar el aislamiento de actor desde el hilo de audio en tiempo real. La
            // reproducción (`playback`) arranca más abajo, en `handle(_:)`, con el primer buffer
            // sintetizado — necesita el formato de audio de ese buffer, no el del micrófono.
            capture.onBuffer = { buffer, _ in
                engine.submit(buffer)
            }
            try capture.start()
        } catch {
            state = .error(error.localizedDescription)
            self.engine = nil
            self.capture = nil
            self.playback = nil
            return
        }
        eventsTask = Task {
            for await event in engine.events {
                handle(event)
            }
        }
        Task {
            do {
                try await engine.start()
            } catch {
                state = .error(error.localizedDescription)
            }
        }
    }

    private func handle(_ event: TranslationEngineEvent) {
        switch event {
        case .partialTranscript(let text), .finalTranscript(let text):
            transcript = text
        case .translatedText(let text):
            if !translation.isEmpty {
                history.insert(translation, at: 0)
                if history.count > Self.maxHistory {
                    history.removeLast()
                }
            }
            translation = text
            lastError = nil
            isTranslating = false
        case .synthesizedAudio(let buffer):
            guard let playback else { return }
            let start = ContinuousClock.now
            if !playbackStarted {
                playbackStarted = (try? playback.start(format: buffer.format)) != nil
            }
            playback.enqueue(buffer)
            latency.record(.audioOutput, duration: start.duration(to: .now))
        case .stageLatency(let stage, let duration):
            latency.record(stage, duration: duration)
            // El reconocimiento termina justo antes de lanzar la traducción — es la señal más
            // cercana que hay a "empieza a traducir" sin añadir un evento nuevo solo para esto.
            if stage == .speechRecognition {
                isTranslating = true
            }
        case .failure(let error):
            lastError = error.message
            isTranslating = false
        }
    }

    private func stopSession() {
        eventsTask?.cancel()
        eventsTask = nil
        capture?.stop()
        playback?.stop()
        capture = nil
        playback = nil
        AudioSessionConfigurator.deactivate()
        state = .idle
        if let engine {
            Task { await engine.stop() }
        }
        engine = nil
    }
}
