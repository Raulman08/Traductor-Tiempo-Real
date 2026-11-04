import AVFoundation
import Foundation
import Observation
import UIKit

/// Orchestrates one translation session: owns the active `TranslationEngine`, the audio engine
/// (capture + playback, `AudioEngineManager`), and the latency breakdown shown in `ContentView`.
@MainActor
@Observable
final class SessionViewModel {
    private(set) var state: SessionState = .idle {
        didSet {
            if state != oldValue {
                liveActivity.sessionStateChanged(to: state)
            }
        }
    }
    private(set) var transcript: String = ""
    private(set) var translation: String = ""
    private(set) var lastError: String?
    private(set) var isTranslating = false
    /// Todas las frases de la sesión actual, en orden — sin límite: es lo que muestra el chat de
    /// `ContentView` y lo que se guarda entero en `ConversationStore` al parar. La última entrada
    /// coincide con `translation`.
    private(set) var exchanges: [ConversationExchange] = []
    let latency = LatencyRecorder()
    /// Pantalla de bloqueo y Dynamic Island: sigue `state` y cada frase traducida.
    private let liveActivity = LiveActivityController()

    /// "Responder hablando": el usuario mantiene pulsado un botón, habla en español, y al
    /// soltar suena en inglés por el altavoz para la otra persona. Ver docs/MEJORAS.md.
    enum ReplyPhase {
        case idle
        /// Botón pulsado: lo que entra por el micro va al motor español → inglés.
        case speaking
        /// Botón soltado: traduciendo y sonando la respuesta (el micro no escucha a nadie).
        case translating
    }

    private(set) var replyPhase: ReplyPhase = .idle
    /// La puerta de voz oye a alguien hablar ahora mismo (los anillos del botón solo laten
    /// entonces).
    private(set) var isVoiceDetected = false
    /// Lo que el usuario va diciendo en español mientras mantiene pulsado.
    private(set) var replyTranscript = ""
    /// Idioma de la frase en vivo: con "Detectar idioma", lo que dice el usuario en español se
    /// pinta a la derecha mientras lo dice.
    private(set) var liveDirection: TranslationDirection = .otherToMine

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
    /// El arranque del audio y el motor (`beginPipeline()`), para poder esperar a que acabe.
    private var pipelineStart: Task<Void, Never>?
    /// A qué motor va el micrófono (sesión, respuesta o ninguno). Vive toda la vida del view
    /// model: sobrevive a `recoverPipeline()`, que solo cambia el motor de la sesión.
    private let inputRouter = AudioInputRouter()
    /// Puerta de voz entre el micro y el router (batería: el reconocedor se suspende en los
    /// silencios). Una por audio: se recrea con él.
    private var gate: VoiceActivityGate?
    private var replyEngine: (any TranslationEngine)?
    private var replyEventsTask: Task<Void, Never>?
    private var replyFinishTask: Task<Void, Never>?
    private var replyTranslated = false
    private var lastReplyAudioAt: ContinuousClock.Instant?
    /// Frases de la respuesta mandadas a traducir que aún no han vuelto (una respuesta larga se
    /// puede partir en varias por las pausas al hablar).
    private var replyPendingTranslations = 0
    /// Ha llegado el resultado definitivo del reconocedor tras soltar el botón: ya no va a salir
    /// más texto de esta respuesta.
    private var replyFinalSeen = false
    /// Cuándo debería acabar de sonar la respuesta, calculado con la duración de cada trozo de
    /// audio. No depende de los avisos del reproductor, que se pueden perder al cambiar la salida
    /// al altavoz y dejaban el micro sordo hasta 30 s (bug 22/10/2026).
    private var replyAudioEndsAt: ContinuousClock.Instant?
    /// Palabras dudosas que llegaron antes que la traducción de su frase (por texto original).
    private var pendingUncertainWords: [String: [String]] = [:]
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    /// "Detectar idioma" (menú lateral), fijado al pulsar Iniciar: el motor reconoce inglés y
    /// español a la vez y el usuario responde sin pulsar nada.
    private(set) var isAutoDetectSession = false
    /// Con "Detectar idioma", lo que el usuario dice en español suena en inglés por el altavoz
    /// (para la otra persona), con el micro en silencio mientras tanto (si no, se volvería a
    /// reconocer). Cuándo debería acabar de sonar, calculado como en la respuesta.
    private var outgoingAudioEndsAt: ContinuousClock.Instant?
    private var outgoingTask: Task<Void, Never>?
    /// Voz de traducciones retenida mientras alguien sigue hablando (ver `playOrHold`).
    private var heldAudio: [HeldAudio] = []
    private var holdTask: Task<Void, Never>?
    private var heldSince: ContinuousClock.Instant?

    private struct HeldAudio {
        let buffer: AVAudioPCMBuffer
        let phraseEndedAt: ContinuousClock.Instant?
        let outgoing: Bool
    }

    /// Sin palabras nuevas durante esto, la persona ha dejado de hablar: suena la voz retenida.
    private static let holdSilence: Duration = .milliseconds(600)
    /// Margen tras el final de la frase: lo que llegue antes aún puede ser de esa misma frase.
    private static let continuationMargin: Duration = .milliseconds(300)
    /// Última vez que el reconocedor escribió algo nuevo (resultados provisionales): la señal de
    /// "alguien sigue hablando" para no hablar encima. Antes era el volumen del micro (la puerta
    /// de voz), y el ruido, la tele o el eco contaban como voz: la voz esperaba aunque nadie
    /// hablara (peor caso 3,1 s, antes 0,9 s; 26/10/2026). El ruido no escribe palabras.
    private var lastWordsAt: ContinuousClock.Instant?
    /// Como mucho se retiene esto: si alguien habla sin parar, la voz acaba sonando igual. Antes
    /// 8 s: con ruido de fondo, la tele o un vídeo casi nunca hay silencio, y casi todas las
    /// frases esperaban el máximo (media 6,4 s, peor 8,9 s; 26/10/2026). 2 s bastan para la
    /// pausa a media frase, que es para lo que existe.
    private static let maxHold: Duration = .seconds(2)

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
        state = .error(String(localized: "Permiso de micrófono denegado. Actívalo en Ajustes → Privacidad → Micrófono."))
    }

    /// Un ajuste que solo se aplica al pulsar Iniciar ("Detectar idioma") cambiado a mitad de
    /// conversación: se avisa en vez de rehacer el motor en marcha.
    /// Con el idioma sin descargar del todo, la primera frase tarda o falla (la traducción no se
    /// descargaba sola: bug 24/10/2026, japonés). No impide empezar: avisa de dónde descargarlo.
    private func warnIfLanguageNotDownloaded() {
        let language = ConversationLanguage.current
        Task {
            guard !(await language.isReady()), state == .listening else { return }
            lastError = String(localized: "El \(language.name) no está descargado del todo. Para descargarlo, detén la conversación y toca \(language.shortName) → \(ConversationLanguage.mine.shortName) arriba (o \(ConversationLanguage.translationSettingsPath)).")
        }
    }

    /// El idioma de la otra persona no se cambia a mitad de conversación: reconocedor, traducción
    /// y voz tienen que ir con el mismo.
    func reportLanguageChangeNeedsStop() {
        lastError = String(localized: "Para cambiar de idioma, detén la conversación.")
    }

    func reportSettingAppliesNextSession() {
        lastError = String(localized: "Se aplicará en la próxima conversación (al pulsar Iniciar).")
    }

    /// Si hay algo de la última conversación todavía en pantalla — decide si se muestra el botón
    /// de limpiar.
    var hasConversationOnScreen: Bool {
        !transcript.isEmpty || !translation.isEmpty || !exchanges.isEmpty
    }

    /// Hay una conversación en marcha, escuchando o en pausa: el botón principal es "Detener".
    var isInSession: Bool {
        state == .listening || state == .paused
    }

    /// Solo con la conversación terminada: en pausa todavía no se ha guardado.
    var canClearConversation: Bool {
        !isInSession && hasConversationOnScreen
    }

    /// Quita de la pantalla la última conversación al terminar. No borra nada guardado: la
    /// conversación ya se guardó entera en `ConversationStore` al pulsar "Detener". Solo con la
    /// sesión terminada, para no vaciar `exchanges` a mitad de una conversación que aún se va a
    /// guardar (también en pausa).
    func clearConversation() {
        guard !isInSession else { return }
        transcript = ""
        translation = ""
        exchanges = []
        lastError = nil
        isTranslating = false
        latency.reset()
    }

    /// Botón principal (y el atajo de Siri/botón de Acción): iniciar, o terminar la conversación
    /// (también desde la pausa).
    func toggle() {
        switch state {
        case .idle, .error:
            startSession()
        case .listening, .paused:
            stopSession()
        }
    }

    /// Órdenes desde fuera de la pantalla: atajos, Centro de Control y botones de la Live
    /// Activity (ver `AppCommands`), con la app a menudo en segundo plano. Al iniciar o reanudar
    /// no termina hasta que el micrófono escucha (o falla): ver `AppCommands.handler`.
    func perform(_ command: AppCommands.Command) async {
        switch command {
        case .toggle:
            toggle()
        case .pause:
            if state == .listening { pauseSession() }
        case .resume:
            if state == .paused { resumeSession() }
        case .stop:
            if isInSession { stopSession() }
        }
        if state == .listening {
            await pipelineStart?.value
        }
        print("[Traductor] Orden \(command) hecha → \(state)")
    }

    /// "Solo subtítulos": no suena nada automáticamente (lo de la otra persona, ni lo propio con
    /// "Detectar idioma"); "Responder" sí suena, porque mantenerlo es pedir que se oiga. Se lee
    /// en cada frase: cambiarlo vale ya, a mitad de conversación. La voz se sigue generando (el
    /// motor no sabe de esto) y se descarta aquí: es lo más barato del proceso.
    private var isSubtitlesOnly: Bool {
        UserDefaults.standard.bool(forKey: EngineConfiguration.subtitlesOnlyKey)
    }

    // MARK: - Pausa

    /// Botón de pausa: escuchando → en pausa, en pausa → escuchando.
    func togglePause() {
        switch state {
        case .listening: pauseSession()
        case .paused: resumeSession()
        case .idle, .error: break
        }
    }

    /// Deja de escuchar sin terminar la conversación: libera el micrófono y el audio (como al
    /// detener), pero no guarda ni borra nada.
    ///
    /// La frase que se estuviera diciendo **no se pierde** (bug 22/10/2026: se borraba): se
    /// cierra como al soltar "Responder" (`finishSpeaking()`) y se traduce; llega al chat porque
    /// la escucha de eventos de ese motor sigue unos segundos más. Su voz no suena (el audio ya
    /// está parado). Después se para el motor y se deja de escuchar sus eventos, para que no
    /// quede funcionando en paralelo al de la reanudación.
    private func pauseSession() {
        guard state == .listening else { return }
        if replyPhase != .idle {
            finishReply()
        }
        stopObservingAudioSessionNotifications()
        if let engine {
            engine.finishSpeaking()
            let oldEvents = eventsTask
            Task {
                try? await Task.sleep(for: .seconds(3))
                await engine.stop()
                try? await Task.sleep(for: .seconds(7))
                oldEvents?.cancel()
            }
        }
        engine = nil
        eventsTask = nil
        inputRouter.setMainEngine(nil)
        audio?.stop()
        audio = nil
        AudioSessionConfigurator.deactivate()
        transcript = ""
        isTranslating = false
        isVoiceDetected = false
        gate = nil
        discardHeldAudio()
        finishOutgoing()
        state = .paused
    }

    /// Sigue la misma conversación: motor y audio nuevos (como siempre tras parar), mismas
    /// frases en pantalla.
    private func resumeSession() {
        guard state == .paused else { return }
        state = .listening
        lastError = nil
        isTranslating = false
        inputRouter.setMode(.main)
        beginPipeline()
        observeAudioSessionNotifications()
    }

    private func startSession() {
        warnIfLanguageNotDownloaded()
        state = .listening
        transcript = ""
        translation = ""
        lastError = nil
        isTranslating = false
        exchanges = []
        pendingUncertainWords = [:]
        latency.reset()
        tearDownPipeline()
        liveDirection = .otherToMine
        isAutoDetectSession = EngineConfiguration.isAutoDetectAvailable
            && UserDefaults.standard.bool(forKey: EngineConfiguration.autoDetectLanguageKey)
        inputRouter.setMode(.main)
        beginPipeline()
        observeAudioSessionNotifications()
    }

    /// Crea motor y audio (captura + reproducción) desde cero y los arranca. Lo usa tanto
    /// `startSession()` (sesión nueva, con el estado reseteado) como `recoverPipeline()` (misma
    /// sesión, tras una interrupción de audio o un cambio de ruta) — la diferencia la pone el
    /// caller, no este método.
    private func beginPipeline() {
        TranslationBridge.prewarm()
        let engine = (isAutoDetectSession ? EngineConfiguration.makeAutoDetectEngine() : nil) ?? makeEngine()
        self.engine = engine
        let audio = AudioEngineManager()
        self.audio = audio
        // El micro pasa por el router (se captura él, no `self`, para no cruzar el aislamiento
        // de actor desde el hilo de audio en tiempo real): normalmente va a este motor, pero
        // mientras se responde va al de la respuesta. El modo actual se respeta: si esto es una
        // recuperación a mitad de una respuesta, sigue yendo a la respuesta.
        inputRouter.setMainEngine(engine)
        // Micro → puerta de voz → router. Mientras se responde, la puerta deja pasar todo (el
        // botón ya decide cuándo se habla).
        let gate = VoiceActivityGate(sensitivity: .normal)
        self.gate = gate
        isVoiceDetected = false
        gate.setBypass(replyPhase != .idle)
        gate.sink = { [inputRouter] buffer in
            inputRouter.route(buffer)
        }
        gate.onSpeechStart = { [weak self] in
            self?.voiceStarted(on: gate)
        }
        gate.onSpeechEnd = { [weak self] in
            self?.voiceEnded(on: gate)
        }
        audio.onBuffer = { buffer, _ in
            gate.process(buffer)
        }
        // Antes de cerrar una frase, el motor mira si aún se oye voz (ver `isSpeechOngoing`).
        if #available(iOS 26.0, *), let analyzerEngine = engine as? SpeechAnalyzerEngine {
            analyzerEngine.isSpeechOngoing = { [weak gate] in
                gate?.heardVoice(within: .milliseconds(400)) ?? false
            }
        }
        // Si iOS para el motor por un cambio de configuración de audio, se recrea todo igual
        // que tras una interrupción — si no, el micrófono se queda muerto sin avisar.
        audio.onConfigurationChange = { [weak self] in
            self?.recoverPipeline()
        }
        pipelineStart = Task {
            do {
                // Fuera del hilo principal (ver `AudioSessionConfigurator`): el botón responde
                // al instante en vez de esperar a que el sistema active el audio.
                try await AudioSessionConfigurator.activate()
                // Mientras se activaba, el usuario pudo pulsar Detener o la sesión pudo
                // recrearse (`recoverPipeline()`): si este ya no es el audio actual, no se arranca.
                guard self.audio === audio else { return }
                // Arranca captura y reproducción a la vez, en el mismo motor — fuera del hilo
                // principal: `AVAudioEngine.start()` puede tardar cientos de ms, y en el hilo
                // principal congelaba la animación del botón Iniciar a medias (bug 22/10/2026).
                try await Task.detached(priority: .userInitiated) {
                    try audio.start()
                }.value
                // Si mientras arrancaba se pulsó Detener, este audio ya sobra.
                guard self.audio === audio else {
                    audio.stop()
                    return
                }
            } catch {
                guard self.audio === audio else { return }
                print("[Traductor] No se pudo arrancar el audio: \(error)")
                tearDownPipeline()
                state = .error(Self.startFailure(String(localized: "el audio"), error))
                return
            }
            eventsTask = Task {
                for await event in engine.events {
                    handle(event)
                }
            }
            do {
                try await engine.start()
                // Si la sesión se recreó en mitad de una respuesta, este motor no debe quitarle
                // el reconocimiento al de la respuesta. Y sin nadie hablando, se suspende hasta
                // que la puerta de voz oiga a alguien.
                if replyPhase != .idle || !gate.isSpeaking {
                    engine.suspendListening()
                } else {
                    gate.markReady()
                }
            } catch {
                // Sin limpiar, el audio y el micro seguían en marcha: al Iniciar otra vez había
                // dos micrófonos a la vez y solo se reconocía la primera frase (23/10/2026, tras
                // fallar el arranque desde el Centro de Control).
                guard self.engine === engine else { return }
                print("[Traductor] No se pudo arrancar el reconocimiento: \(error)")
                tearDownPipeline()
                state = .error(Self.startFailure(String(localized: "el reconocimiento de voz"), error))
            }
        }
    }

    /// Para y suelta motor, audio y puerta de voz (lo que deja `beginPipeline()`), sin tocar el
    /// estado ni la conversación. Por si quedó algo de un arranque fallido, también se llama
    /// antes de arrancar.
    private func tearDownPipeline() {
        pipelineStart = nil
        eventsTask?.cancel()
        eventsTask = nil
        audio?.stop()
        audio = nil
        gate = nil
        isVoiceDetected = false
        inputRouter.setMainEngine(nil)
        if let engine {
            Task { await engine.stop() }
        }
        engine = nil
        AudioSessionConfigurator.deactivate()
    }

    /// Mensaje de error que dice en qué paso falló (y si la app estaba en segundo plano, como al
    /// iniciar desde el Centro de Control).
    private static func startFailure(_ step: String, _ error: Error) -> String {
        let background = UIApplication.shared.applicationState == .active ? "" : String(localized: " (app en segundo plano)")
        return String(localized: "No se pudo arrancar \(step)\(background): \(error.localizedDescription) [\(String(describing: error))]")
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
            // El reconocedor repite a menudo el mismo texto; `@Observable` avisaría igualmente y
            // se redibujaría el chat para nada.
            if transcript != text {
                transcript = text
                // Solo lo provisional: el definitivo de una frase ya cerrada llega después de
                // cerrarla y no es que alguien siga hablando.
                if case .partialTranscript = event, !text.isEmpty {
                    lastWordsAt = .now
                }
            }
        case .liveLanguage(let direction):
            liveDirection = direction
        case .translatedText(let source, let target, let direction):
            translation = target
            // La frase en vivo ya está traducida en el chat: fuera (si el reconocedor no va ya
            // por la siguiente). Antes solo se escondía si coincidía con la última frase de la
            // otra persona, y con "Detectar idioma" lo dicho en español se quedaba a la
            // izquierda hasta la frase siguiente (bug 23/10/2026).
            if transcript == source {
                transcript = ""
            }
            // Normalmente es la otra persona en inglés; con "Detectar idioma", lo dicho en
            // español es del usuario.
            appendExchange(ConversationExchange(
                original: source,
                translation: target,
                direction: direction,
                speaker: direction == .otherToMine ? .other : .me
            ))
            lastError = nil
            isTranslating = false
            // Sin voz, el retraso que se nota es hasta que sale el texto: pausa hasta cerrar la
            // frase + traducción (las dos etapas de esta frase, que llegan justo antes).
            if isSubtitlesOnly,
               let pause = latency.lastDurations[.speechRecognition],
               let translation = latency.lastDurations[.translation] {
                latency.recordPerceivedDelay(pause + translation)
            }
        case .uncertainWords(let source, let words):
            markUncertain(words, in: source, speaker: .other)
        case .synthesizedAudio(let buffer, let phraseEndedAt, let direction):
            guard !isSubtitlesOnly else { return }
            playOrHold(HeldAudio(
                buffer: buffer,
                phraseEndedAt: phraseEndedAt,
                outgoing: direction == .mineToOther
            ))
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

    // MARK: - Puerta de voz

    /// Alguien empieza a hablar: el reconocedor vuelve a escuchar y la puerta le pasa lo
    /// guardado (incluido el medio segundo de antes).
    private func voiceStarted(on gate: VoiceActivityGate) {
        guard self.gate === gate, state == .listening, replyPhase == .idle else { return }
        print("[Traductor] Puerta de voz: voz → reconocedor activo")
        isVoiceDetected = true
        guard let engine else { return }
        engine.resumeListening()
        gate.markReady()
    }

    /// Silencio: el reconocedor se suspende (lo dicho a medias se traduce antes).
    private func voiceEnded(on gate: VoiceActivityGate) {
        guard self.gate === gate else { return }
        isVoiceDetected = false
        guard state == .listening, replyPhase == .idle else { return }
        print("[Traductor] Puerta de voz: silencio → reconocedor en pausa")
        engine?.suspendListening()
    }

    // MARK: - No hablar encima: la voz espera a que se deje de hablar

    /// Sin auriculares, mientras suena una traducción el micro se ignora (protección contra eco),
    /// y lo que se dijera en ese rato se perdía entero ("I went to the store… and bought some
    /// milk" → solo la 1ª parte, 23/10/2026). Ahora, si después de cerrar la frase el reconocedor
    /// sigue escribiendo palabras (la persona continúa), la voz se retiene hasta `holdSilence` sin
    /// palabras nuevas, como mucho `maxHold`; el texto sale igual de rápido. Si la persona se
    /// calla al acabar la frase, no se espera nada.
    /// Lo mismo con lo que el usuario dice en español con "Detectar idioma": mientras suena, el
    /// micro está en silencio también con auriculares. Con auriculares, lo de la otra persona
    /// suena sin esperar (el micro sigue escuchando).
    private func playOrHold(_ item: HeldAudio) {
        if heldAudio.isEmpty && !shouldHoldVoice(item) {
            if item.phraseEndedAt != nil {
                latency.record(.voiceHold, duration: .zero)
            }
            play(item)
            return
        }
        heldAudio.append(item)
        guard holdTask == nil else { return }
        print("[Traductor] Voz retenida: alguien sigue hablando")
        let heldAt = ContinuousClock.now
        heldSince = heldAt
        holdTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                let waited = heldAt.duration(to: .now)
                let stillTalking = self.lastWordsAt.map { $0.duration(to: .now) < Self.holdSilence } ?? false
                if !stillTalking || waited > Self.maxHold {
                    print("[Traductor] Voz retenida: suena tras \(waited)")
                    self.releaseHeldAudio()
                    return
                }
            }
        }
    }

    private func shouldHoldVoice(_ item: HeldAudio) -> Bool {
        guard let audio else { return false }
        guard item.outgoing || audio.outputIsSpeaker else { return false }
        // Si ya suena algo, el micro ya está ignorado: esperar solo dejaría un hueco.
        guard !audio.isPlaybackActive else { return false }
        // Solo el primer trozo de cada frase decide (los siguientes ya van detrás).
        guard let phraseEndedAt = item.phraseEndedAt, let lastWordsAt else { return false }
        // Palabras nuevas después de cerrar esta frase, y recientes: la persona sigue hablando.
        return lastWordsAt > phraseEndedAt + Self.continuationMargin
            && lastWordsAt.duration(to: .now) < Self.holdSilence
    }

    private func releaseHeldAudio() {
        holdTask?.cancel()
        holdTask = nil
        let items = heldAudio
        heldAudio = []
        if let heldSince {
            latency.record(.voiceHold, duration: heldSince.duration(to: .now))
        }
        heldSince = nil
        guard state == .listening else { return }
        for item in items {
            play(item)
        }
    }

    private func discardHeldAudio() {
        holdTask?.cancel()
        holdTask = nil
        heldAudio = []
        heldSince = nil
    }

    private func play(_ item: HeldAudio) {
        // Retenida antes de activar "Solo subtítulos": ya no suena.
        guard !isSubtitlesOnly else { return }
        if item.outgoing {
            playOutgoing(item.buffer, phraseEndedAt: item.phraseEndedAt)
        } else {
            enqueueMeasured(item.buffer, phraseEndedAt: item.phraseEndedAt)
        }
    }

    // MARK: - Detectar idioma: lo dicho en español suena en inglés por el altavoz

    /// Pone a sonar un trozo de traducción. En el primero de cada frase (`phraseEndedAt`) se mide
    /// cuándo empieza a sonar de verdad, para "Detalles técnicos". Para los dos idiomas: antes
    /// solo se medía lo de la otra persona, y lo dicho por el usuario (Responder, "Detectar
    /// idioma") no salía en el panel (23/10/2026). Si la voz se retuvo (`playOrHold`), la espera
    /// cuenta en el retraso percibido pero no en "Cola + salida de audio".
    private func enqueueMeasured(_ buffer: AVAudioPCMBuffer, phraseEndedAt: ContinuousClock.Instant?) {
        guard let audio else { return }
        guard let phraseEndedAt else {
            audio.enqueue(buffer)
            return
        }
        let readyAt = ContinuousClock.now
        audio.enqueue(buffer) { [weak self] startedAt in
            Task { @MainActor in
                // Al parar, el reproductor también dispara los callbacks de lo que quedaba en
                // cola: eso no ha sonado, no es un retraso real.
                guard let self, self.state == .listening else { return }
                self.latency.record(.audioOutput, duration: readyAt.duration(to: startedAt))
                self.latency.recordPerceivedDelay(phraseEndedAt.duration(to: startedAt))
                self.logPhraseTiming(total: phraseEndedAt.duration(to: startedAt))
            }
        }
    }

    /// Una línea por frase en la consola con el desglose, y si la pantalla estaba bloqueada (la
    /// voz tardaba más con el iPhone bloqueado, 23/10/2026).
    private func logPhraseTiming(total: Duration) {
        let screen = UIApplication.shared.applicationState == .active ? "app delante" : "app en segundo plano/bloqueado"
        let parts = PipelineStage.allCases.compactMap { stage -> String? in
            guard stage != .capture, let duration = latency.lastDurations[stage] else { return nil }
            return "\(stage.label) \(Self.milliseconds(duration))"
        }
        print("[Traductor] Tiempos (\(screen)): total \(Self.milliseconds(total)) · \(parts.joined(separator: " · "))")
    }

    private static func milliseconds(_ duration: Duration) -> String {
        "\(Int((Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18) * 1000)) ms"
    }

    private func playOutgoing(_ buffer: AVAudioPCMBuffer, phraseEndedAt: ContinuousClock.Instant?) {
        let now = ContinuousClock.now
        if outgoingAudioEndsAt == nil {
            print("[Traductor] Detectar idioma: \(ConversationLanguage.current.name) → altavoz, micro en silencio")
            AudioSessionConfigurator.setForceSpeaker(true)
            inputRouter.setMode(.muted)
        }
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        outgoingAudioEndsAt = max(outgoingAudioEndsAt ?? now, now) + .seconds(seconds)
        enqueueMeasured(buffer, phraseEndedAt: phraseEndedAt)
        guard outgoingTask == nil else { return }
        // Como en `waitForReplyToFinish`: manda el final calculado; el reproductor solo puede
        // alargarlo como mucho 1,5 s (sus avisos se pueden perder al cambiar de salida).
        outgoingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, let endsAt = self.outgoingAudioEndsAt else { return }
                let pastEnd = endsAt.duration(to: .now)
                let stillPlaying = self.audio?.isPlaybackActive ?? false
                if (pastEnd > .milliseconds(300) && !stillPlaying) || pastEnd > .milliseconds(1500) {
                    self.finishOutgoing()
                    return
                }
            }
        }
    }

    /// Vuelta a la normalidad: salida a donde estaba y el micro escuchando otra vez.
    private func finishOutgoing() {
        outgoingTask?.cancel()
        outgoingTask = nil
        guard outgoingAudioEndsAt != nil else { return }
        outgoingAudioEndsAt = nil
        AudioSessionConfigurator.setForceSpeaker(false)
        if state == .listening, replyPhase == .idle {
            inputRouter.setMode(.main)
            // Empieza limpia: lo que oyó mientras sonaba era el propio altavoz.
            gate?.requestReset()
        }
        print("[Traductor] Detectar idioma: fin del \(ConversationLanguage.current.name) → micro escuchando")
    }

    // MARK: - Responder hablando

    /// Botón "Responder" pulsado. Si la sesión estaba parada, la inicia (para poder hablar
    /// primero). Mientras dure: el micro va al motor español → inglés, y la salida al altavoz
    /// del iPhone aunque haya auriculares (la otra persona tiene que oír la respuesta).
    func beginReply() {
        guard replyPhase == .idle else { return }
        // En pausa se reanuda la misma conversación; parada, se empieza una nueva.
        if state == .paused {
            resumeSession()
        } else if state != .listening {
            startSession()
        }
        guard state == .listening else { return }
        // Solo puede haber un reconocimiento de voz activo: el de la otra persona se suspende
        // mientras se responde (si no, se cortaban el uno al otro en bucle, bug 22/10/2026).
        engine?.suspendListening()
        gate?.setBypass(true)
        isVoiceDetected = false
        let reply = EngineConfiguration.makeEngine(direction: .mineToOther)
        replyEngine = reply
        replyTranscript = ""
        replyTranslated = false
        lastReplyAudioAt = nil
        replyPendingTranslations = 0
        replyFinalSeen = false
        replyAudioEndsAt = nil
        replyPhase = .speaking
        print("[Traductor] Respuesta: empieza (micro → \(ConversationLanguage.mine.name))")
        inputRouter.setReplyEngine(reply)
        inputRouter.setMode(.reply)
        AudioSessionConfigurator.setForceSpeaker(true)
        replyEventsTask = Task {
            for await event in reply.events {
                handleReply(event)
            }
        }
        Task {
            do {
                try await reply.start()
            } catch {
                lastError = error.localizedDescription
                if replyEngine === reply {
                    finishReply()
                }
            }
        }
    }

    /// Botón soltado: se cierra la frase ya (sin esperar pausa), el micro deja de escuchar a
    /// nadie para no volver a traducir la respuesta que va a sonar por el altavoz, y cuando ha
    /// terminado de sonar se vuelve a escuchar a la otra persona.
    func endReply() {
        guard replyPhase == .speaking, let reply = replyEngine else { return }
        replyPhase = .translating
        replyFinalSeen = false
        inputRouter.setMode(.muted)
        print("[Traductor] Respuesta: botón soltado (micro en silencio hasta que suene)")
        reply.finishSpeaking()
        let releasedAt = ContinuousClock.now
        replyFinishTask = Task { [weak self] in
            guard let reason = await self?.waitForReplyToFinish(releasedAt: releasedAt) else { return }
            guard !Task.isCancelled else { return }
            print("[Traductor] Respuesta: termina (\(reason)) → micro vuelve a la otra persona")
            self?.finishReply()
        }
    }

    /// Espera a que la respuesta haya terminado de sonar, y devuelve por qué (para la consola).
    ///
    /// 1. Que no salga más texto: llegó el resultado definitivo tras soltar (o pasaron 1,6 s, el
    ///    respaldo de `finishSpeaking()`), y todas las frases mandadas a traducir han vuelto.
    /// 2. Que haya sonado: pasado el final calculado (`replyAudioEndsAt`) y el reproductor sin
    ///    nada en cola. Si el reproductor sigue diciendo que suena (aviso perdido), como mucho
    ///    1,5 s después del final calculado.
    /// Si no se dijo nada (sin texto ni traducción), se termina enseguida.
    private func waitForReplyToFinish(releasedAt: ContinuousClock.Instant) async -> String {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
            let now = ContinuousClock.now
            let sinceRelease = releasedAt.duration(to: now)
            if sinceRelease > .seconds(20) { return "tiempo máximo" }

            let noMoreText = replyFinalSeen || sinceRelease > .milliseconds(1600)
            guard noMoreText, replyPendingTranslations == 0 else { continue }
            guard replyTranslated else { return "no se dijo nada" }
            guard let endsAt = replyAudioEndsAt else {
                // Sin voz en ese idioma (tagalo): no va a llegar audio, no hay nada que esperar.
                if !TranslationDirection.mineToOther.targetLanguage.hasVoice { return "sin voz" }
                // Traducida, pero la voz aún no ha empezado a llegar.
                if sinceRelease > .seconds(6) { return "sin audio" }
                continue
            }
            let pastEnd = endsAt.duration(to: now)
            let stillPlaying = audio?.isPlaybackActive ?? false
            if pastEnd > .milliseconds(300) && !stillPlaying { return "ha sonado" }
            if pastEnd > .milliseconds(1500) { return "ha sonado (estimado)" }
        }
        return "cancelada"
    }

    /// Vuelta a la normalidad: el micro vuelve a la otra persona y la salida a los auriculares.
    private func finishReply() {
        replyFinishTask?.cancel()
        replyFinishTask = nil
        replyEventsTask?.cancel()
        replyEventsTask = nil
        if let reply = replyEngine {
            Task { await reply.stop() }
        }
        replyEngine = nil
        inputRouter.setReplyEngine(nil)
        inputRouter.setMode(.main)
        // El motor de la otra persona sigue suspendido: la puerta de voz lo reanudará en cuanto
        // oiga hablar (se pone en "silencio" para empezar limpia tras la respuesta).
        gate?.setBypass(false)
        gate?.requestReset()
        print("[Traductor] Micro → otra persona (modo \(state == .listening ? "escuchando" : "parado"))")
        AudioSessionConfigurator.setForceSpeaker(false)
        replyPhase = .idle
        replyTranscript = ""
    }

    private func handleReply(_ event: TranslationEngineEvent) {
        switch event {
        case .partialTranscript(let text):
            if replyPhase != .idle, replyTranscript != text {
                replyTranscript = text
            }
        case .finalTranscript(let text):
            if replyPhase != .idle, replyTranscript != text {
                replyTranscript = text
            }
            if replyPhase == .translating {
                replyFinalSeen = true
            }
        case .translatedText(let source, let target, _):
            appendExchange(ConversationExchange(
                original: source,
                translation: target,
                direction: .mineToOther,
                speaker: .me
            ))
            replyTranslated = true
            replyPendingTranslations = max(0, replyPendingTranslations - 1)
            replyTranscript = ""
            lastError = nil
        case .synthesizedAudio(let buffer, let phraseEndedAt, _):
            enqueueMeasured(buffer, phraseEndedAt: phraseEndedAt)
            let now = ContinuousClock.now
            lastReplyAudioAt = now
            let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
            replyAudioEndsAt = max(replyAudioEndsAt ?? now, now) + .seconds(seconds)
        case .uncertainWords(let source, let words):
            markUncertain(words, in: source, speaker: .me)
        case .liveLanguage:
            break
        case .stageLatency(let stage, let duration):
            // También al panel (antes solo las de la otra persona). Además, "speechRecognition"
            // dice que una frase de la respuesta se ha mandado a traducir.
            latency.record(stage, duration: duration)
            if stage == .speechRecognition {
                replyPendingTranslations += 1
            }
        case .failure(let error):
            if case .translationFailed(_) = error {
                replyPendingTranslations = max(0, replyPendingTranslations - 1)
            }
            lastError = error.message
        }
    }

    // MARK: - Editar frases

    /// Corrección a mano de una frase de la conversación en curso (escuchando, en pausa o recién
    /// terminada): se guarda tal cual al pulsar Detener. Ver también
    /// `ConversationStore.updateExchange` para las ya guardadas.
    func updateExchange(_ id: UUID, original: String, translation: String) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].update(original: original, translation: translation)
    }

    // MARK: - Palabras dudosas (paso 11)

    /// Añade una frase al chat, con sus palabras dudosas si ya habían llegado.
    private func appendExchange(_ exchange: ConversationExchange) {
        var exchange = exchange
        exchange.uncertainWords = pendingUncertainWords.removeValue(forKey: exchange.original) ?? []
        exchanges.append(exchange)
        liveActivity.show(
            original: exchange.original,
            translation: exchange.translation,
            isMine: exchange.speaker == .me
        )
    }

    /// Las palabras dudosas llegan con el resultado definitivo del reconocedor, que puede ser
    /// antes o después de la traducción: si la frase ya está en el chat se marca ahí; si no, se
    /// guarda hasta que llegue (`appendExchange`).
    private func markUncertain(_ words: [String], in source: String, speaker: ConversationExchange.Speaker) {
        if let index = exchanges.lastIndex(where: { $0.original == source && $0.speaker == speaker }) {
            exchanges[index].uncertainWords = words
        } else {
            pendingUncertainWords[source] = words
        }
    }

    // MARK: - Parar

    private func stopSession() {
        if replyPhase != .idle {
            finishReply()
        }
        conversationStore.save(exchanges)
        stopObservingAudioSessionNotifications()
        eventsTask?.cancel()
        eventsTask = nil
        audio?.stop()
        audio = nil
        gate = nil
        isVoiceDetected = false
        discardHeldAudio()
        finishOutgoing()
        AudioSessionConfigurator.deactivate()
        state = .idle
        if let engine {
            Task { await engine.stop() }
        }
        engine = nil
    }
}
