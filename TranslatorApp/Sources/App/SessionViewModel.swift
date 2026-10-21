import AVFoundation
import Foundation
import Observation

/// Orchestrates one translation session: owns the active `TranslationEngine`, the audio engine
/// (capture + playback, `AudioEngineManager`), and the latency breakdown shown in `ContentView`.
@MainActor
@Observable
final class SessionViewModel {
    private(set) var state: SessionState = .idle
    private(set) var transcript: String = ""
    private(set) var translation: String = ""
    private(set) var lastError: String?
    private(set) var isTranslating = false
    /// Todas las frases de la sesión actual, en orden — sin límite, es lo que se guarda entero
    /// en `ConversationStore` al parar. `translation` sigue siendo la frase actual/protagonista;
    /// la última entrada aquí coincide con ella.
    private(set) var exchanges: [ConversationExchange] = []
    private static let maxHistoryDisplay = 5
    let latency = LatencyRecorder()

    /// Lo ya dicho ANTES de la frase actual, más reciente primero, acotado a
    /// `maxHistoryDisplay` para no crecer sin límite en pantalla — a diferencia de `exchanges`,
    /// que guarda la conversación completa para el historial guardado.
    var previousExchanges: [ConversationExchange] {
        Array(exchanges.dropLast().suffix(Self.maxHistoryDisplay).reversed())
    }

    // Motor y audio (captura + reproducción) se crean de cero en cada `startSession()` (no se reutilizan
    // entre sesiones): tanto `SFSpeechRecognizer` como `AVAudioEngine` se han mostrado poco
    // fiables si se reutiliza la misma instancia a través de varios ciclos parar/iniciar — a
    // veces la sesión se queda en "Escuchando" sin que el micrófono ni el reconocimiento lleguen
    // a reactivarse de verdad. Recrearlos todos de cero es la misma solución que ya funcionó
    // para `SFSpeechRecognizer`, aplicada de forma consistente al resto de la pila.
    private let makeEngine: @MainActor () -> any TranslationEngine
    private let conversationStore: ConversationStore
    private var engine: (any TranslationEngine)?
    private var audio: AudioEngineManager?
    private var eventsTask: Task<Void, Never>?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?

    init(
        conversationStore: ConversationStore,
        makeEngine: @escaping @MainActor () -> any TranslationEngine = EngineConfiguration.makeCurrentEngine
    ) {
        self.conversationStore = conversationStore
        self.makeEngine = makeEngine
    }

    /// Llamado desde `ContentView` en cuanto se abre la pantalla, si el usuario deniega el
    /// permiso de micrófono. Avisa de inmediato en vez de dejar que falle más adelante de forma
    /// menos clara al pulsar "Iniciar".
    func reportMicrophonePermissionDenied() {
        guard case .idle = state else { return }
        state = .error("Permiso de micrófono denegado. Actívalo en Ajustes → Privacidad → Micrófono.")
    }

    /// Si hay algo de la última conversación todavía en pantalla — decide si se muestra el botón
    /// de limpiar.
    var hasConversationOnScreen: Bool {
        !transcript.isEmpty || !translation.isEmpty || !exchanges.isEmpty
    }

    /// Quita de la pantalla la última conversación al terminar. No borra nada guardado: la
    /// conversación ya se guardó entera en `ConversationStore` al pulsar "Detener". Solo con la
    /// sesión parada, para no vaciar `exchanges` a mitad de una conversación que aún se va a
    /// guardar.
    func clearConversation() {
        guard state != .listening else { return }
        transcript = ""
        translation = ""
        exchanges = []
        lastError = nil
        isTranslating = false
        latency.reset()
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
        exchanges = []
        latency.reset()
        beginPipeline()
        observeAudioSessionNotifications()
    }

    /// Crea motor y audio (captura + reproducción) desde cero y los arranca. Lo usa tanto
    /// `startSession()` (sesión nueva, con el estado reseteado) como `recoverPipeline()` (misma
    /// sesión, tras una interrupción de audio o un cambio de ruta) — la diferencia la pone el
    /// caller, no este método.
    private func beginPipeline() {
        let engine = makeEngine()
        self.engine = engine
        let audio = AudioEngineManager()
        self.audio = audio
        // `engine.submit` no es main-actor, así que se captura directamente (no vía `self`)
        // para no cruzar el aislamiento de actor desde el hilo de audio en tiempo real.
        audio.onBuffer = { buffer, _ in
            engine.submit(buffer)
        }
        // Si iOS para el motor por un cambio de configuración de audio, se recrea todo igual
        // que tras una interrupción — si no, el micrófono se queda muerto sin avisar.
        audio.onConfigurationChange = { [weak self] in
            self?.recoverPipeline()
        }
        Task {
            do {
                // Fuera del hilo principal (ver `AudioSessionConfigurator`): el botón responde
                // al instante en vez de esperar a que el sistema active el audio.
                try await AudioSessionConfigurator.activate()
                // Mientras se activaba, el usuario pudo pulsar Detener o la sesión pudo
                // recrearse (`recoverPipeline()`): si este ya no es el audio actual, no se arranca.
                guard self.audio === audio else { return }
                // Arranca captura y reproducción a la vez, en el mismo motor.
                try audio.start()
            } catch {
                guard self.audio === audio else { return }
                state = .error(error.localizedDescription)
                self.engine = nil
                self.audio = nil
                return
            }
            eventsTask = Task {
                for await event in engine.events {
                    handle(event)
                }
            }
            do {
                try await engine.start()
            } catch {
                state = .error(error.localizedDescription)
            }
        }
    }

    /// Llamado cuando una llamada/Siri interrumpe el audio y el sistema avisa de que se puede
    /// reanudar, o cuando cambia la ruta a mitad de sesión (auriculares Bluetooth
    /// conectados/desconectados) — los dos casos típicos de una sesión larga en segundo plano
    /// (pantalla bloqueada o app no visible, pero no cerrada). Recrea motor/captura/reproducción
    /// igual que `beginPipeline()` — la misma solución que ya usa el resto del proyecto para
    /// `AVAudioEngine`/`SFSpeechRecognizer` poco fiables tras un cambio de estado, ver
    /// PROJECT_STATUS.md — pero sin tocar `state` ni el transcript/historial: para el usuario la
    /// conversación sigue siendo la misma, solo se reconecta el audio por debajo.
    private func recoverPipeline() {
        guard case .listening = state else { return }
        eventsTask?.cancel()
        eventsTask = nil
        audio?.stop()
        audio = nil
        if let oldEngine = engine {
            Task { await oldEngine.stop() }
        }
        engine = nil
        beginPipeline()
    }

    /// Sin esto, una sesión en segundo plano se queda "escuchando" en la UI sin que el micrófono
    /// ni la síntesis vuelvan a funcionar de verdad en cuanto entra una llamada o se desconectan
    /// los auriculares — ver docs/ARCHITECTURE.md §Background audio.
    private func observeAudioSessionNotifications() {
        let center = NotificationCenter.default
        interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: typeValue) == .ended else { return }
            // La clave de opciones solo viene en notificaciones de tipo `.ended`; que falte (el
            // `?? 0`) se trata como "no reanudar", el mismo criterio que recomienda Apple.
            let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            guard AVAudioSession.InterruptionOptions(rawValue: optionsValue).contains(.shouldResume) else { return }
            Task { @MainActor in
                self?.recoverPipeline()
            }
        }
        routeChangeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let reasonValue = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
            guard reason == .oldDeviceUnavailable || reason == .newDeviceAvailable else { return }
            Task { @MainActor in
                self?.recoverPipeline()
            }
        }
    }

    private func stopObservingAudioSessionNotifications() {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
        }
        interruptionObserver = nil
        routeChangeObserver = nil
    }

    private func handle(_ event: TranslationEngineEvent) {
        switch event {
        case .partialTranscript(let text), .finalTranscript(let text):
            transcript = text
        case .translatedText(let source, let target):
            translation = target
            exchanges.append(ConversationExchange(english: source, spanish: target))
            lastError = nil
            isTranslating = false
        case .synthesizedAudio(let buffer, let phraseEndedAt):
            guard let audio else { return }
            guard let phraseEndedAt else {
                audio.enqueue(buffer)
                return
            }
            // Primer buffer de una frase: se mide cuándo empieza a sonar de verdad.
            let readyAt = ContinuousClock.now
            audio.enqueue(buffer) { [weak self] startedAt in
                Task { @MainActor in
                    // Al parar, el reproductor también dispara los callbacks de lo que quedaba en
                    // cola: eso no ha sonado, no es un retraso real.
                    guard let self, self.state == .listening else { return }
                    self.latency.record(.audioOutput, duration: readyAt.duration(to: startedAt))
                    self.latency.recordPerceivedDelay(phraseEndedAt.duration(to: startedAt))
                }
            }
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
        conversationStore.save(exchanges)
        stopObservingAudioSessionNotifications()
        eventsTask?.cancel()
        eventsTask = nil
        audio?.stop()
        audio = nil
        AudioSessionConfigurator.deactivate()
        state = .idle
        if let engine {
            Task { await engine.stop() }
        }
        engine = nil
    }
}
