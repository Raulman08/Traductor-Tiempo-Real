import AVFoundation
import Foundation
import Observation
import UIKit

/// Modo conversación con dos iPhones (docs/MEJORAS.md, "Modo de dos iPhones"). Aparte del modo
/// normal: tiene su propio motor, audio y chat.
///
/// Cada iPhone escucha **solo a su dueño, en su idioma** (`myDirection`): reconoce, traduce y
/// envía el texto ya traducido al otro iPhone, que lo **dice en voz alta** en su idioma. Así cada
/// persona oye a la otra en su idioma, por su iPhone (con o sin auriculares). Los dos ven el
/// mismo chat y cada uno lo guarda en su historial al terminar.
@MainActor
@Observable
final class TwoPhoneSession {
    let link = PeerLink()

    /// En qué idioma habla el dueño de ESTE iPhone: `.spanishToForeign` = habla español.
    var myDirection: TranslationDirection = .spanishToForeign
    private(set) var peerDirection: TranslationDirection?
    private(set) var exchanges: [ConversationExchange] = []
    /// El micro de este iPhone está escuchando a su dueño. Silenciarlo no corta el audio: se
    /// sigue oyendo al otro.
    private(set) var isMicOn = false
    /// Audio y motor en marcha (desde que se conecta hasta que se sale).
    private(set) var isRunning = false
    /// Lo que el dueño va diciendo, en vivo.
    private(set) var transcript = ""
    private(set) var isTranslating = false
    private(set) var lastError: String?
    /// La otra persona ha terminado la conversación.
    private(set) var peerLeft = false
    /// Con quién se está hablando (para el nombre de la conversación guardada).
    private(set) var peerName: String?
    /// Al volver a conectar con frases en pantalla: preguntar si se sigue esa conversación o se
    /// empieza otra (antes se seguía siempre, aunque se hubiera cambiado de idioma, 27/10/2026).
    private(set) var isAskingContinueOrNew = false
    /// Con quién era la conversación que hay en pantalla (para guardarla con su nombre).
    private var conversationPeerName: String?
    /// Lo último que reconoció el motor de este iPhone: si su traducción falla, se manda al otro
    /// para que la traduzca él.
    private var lastFinalText: String?

    /// "Mantener para hablar": el micro solo escucha mientras se mantiene pulsado el botón. Por
    /// defecto: estando cerca, el micro de cada iPhone oía también a la otra persona y lo
    /// traducía (prueba del usuario, 22/10/2026). Se recuerda la elección.
    private(set) var holdToTalk: Bool = UserDefaults.standard.object(forKey: "twoPhone.holdToTalk") as? Bool ?? true

    func setHoldToTalk(_ enabled: Bool) {
        guard holdToTalk != enabled else { return }
        holdToTalk = enabled
        UserDefaults.standard.set(enabled, forKey: "twoPhone.holdToTalk")
        guard isRunning else { return }
        gate?.setBypass(enabled)
        gate?.requestReset()
        setMic(on: !enabled)
    }
    /// El dedo está sobre el botón (modo "Mantener para hablar").
    private(set) var isHolding = false

    private let conversationStore: ConversationStore
    private var engine: (any TranslationEngine)?
    private var audio: AudioEngineManager?
    private var eventsTask: Task<Void, Never>?
    /// Silenciar el micro = no pasarle audio al motor (y suspender su reconocimiento).
    private let inputRouter = AudioInputRouter()
    /// Puerta de voz en "Siempre escuchando", solo con la voz CERCANA (`nearVoiceOnly`): así el
    /// micro de este iPhone no traduce a la otra persona, que habla a un metro (problema de la
    /// primera prueba, 22/10/2026). En "Mantener para hablar" deja pasar todo (manda el botón).
    private var gate: VoiceActivityGate?
    /// Dice en voz alta las frases que llegan del otro iPhone. `nonisolated(unsafe)`: el
    /// callback de `write` llega en un hilo del sintetizador (igual que en `OnDeviceEngine`).
    private nonisolated(unsafe) let synthesizer = AVSpeechSynthesizer()

    init(conversationStore: ConversationStore) {
        self.conversationStore = conversationStore
        link.onMessage = { [weak self] message in
            self?.receive(message)
        }
        link.onConnected = { [weak self] in
            self?.didConnect()
        }
    }

    var bothSpeakSameLanguage: Bool {
        peerDirection == myDirection
    }

    func startSearching(displayName: String) {
        peerLeft = false
        link.start(displayName: displayName, direction: myDirection, language: .current)
    }

    // MARK: - Conexión

    private func didConnect() {
        if case .connected(let name) = link.status {
            peerName = name
        }
        if exchanges.isEmpty {
            conversationPeerName = peerName
        } else if !link.isReconnection {
            // Reconexión automática tras un corte: la misma conversación, sin preguntar.
            isAskingContinueOrNew = true
        }
        print("[Traductor] Dos iPhones: conectado con \(peerName ?? "?"); yo hablo \(myDirection == .spanishToForeign ? "español" : ForeignLanguage.current.identifier)")
        link.send(PeerMessage(kind: .hello, speakerDirection: myDirection, language: ForeignLanguage.current.identifier))
        // La pantalla no se apaga sola mientras se conversa.
        UIApplication.shared.isIdleTimerDisabled = true
        startAudio()
    }

    private func receive(_ message: PeerMessage) {
        print("[Traductor] Dos iPhones: recibido \(message.kind.rawValue)")
        switch message.kind {
        case .hello:
            peerDirection = message.speakerDirection
            adoptPeerLanguage(from: message)
        case .phrase:
            guard let original = message.original else { return }
            let direction = message.speakerDirection ?? peerDirection ?? (myDirection == .spanishToForeign ? .foreignToSpanish : .spanishToForeign)
            guard let translation = message.translation else {
                translateForPeer(original, direction: direction)
                return
            }
            exchanges.append(ConversationExchange(
                original: original,
                translation: translation,
                direction: direction,
                speaker: .other
            ))
            speak(translation, in: direction)
        case .translated:
            // Mi frase, traducida en el otro iPhone (este no tenía el idioma).
            guard let original = message.original, let translation = message.translation else { return }
            exchanges.append(ConversationExchange(
                original: original,
                translation: translation,
                direction: myDirection,
                speaker: .me
            ))
            isTranslating = false
        case .bye:
            peerLeft = true
            stopAudio()
        }
    }

    /// Si el otro es quien no habla español, su idioma es el de la conversación: este iPhone lo
    /// adopta como "idioma de la otra persona" (así no hay que elegir lo mismo a mano en los dos).
    /// Vale aunque el motor ya esté en marcha: aquí el motor reconoce español, y la traducción y
    /// la voz leen el idioma en cada frase.
    private func adoptPeerLanguage(from message: PeerMessage) {
        guard message.speakerDirection == .foreignToSpanish, myDirection == .spanishToForeign,
              let identifier = message.language else { return }
        let language = ForeignLanguage(identifier: identifier)
        guard language.translationLanguage != ForeignLanguage.current.translationLanguage else { return }
        print("[Traductor] Dos iPhones: el otro habla \(identifier) → se adopta")
        UserDefaults.standard.set(language == .english ? "" : identifier, forKey: ForeignLanguage.storageKey)
        Task {
            if !(await language.isReady()) {
                lastError = "Para traducir al \(language.name), descárgalo: sal de este modo y toca \(language.shortName) → ES en la pantalla principal (o \(ForeignLanguage.translationSettingsPath))."
            }
        }
    }

    func continueConversation() {
        isAskingContinueOrNew = false
    }

    /// La de antes se guarda en el historial (como al terminar) y el chat empieza vacío.
    func startNewConversation() {
        isAskingContinueOrNew = false
        conversationStore.save(exchanges, title: (conversationPeerName ?? peerName).map { "Con \($0)" })
        exchanges = []
        conversationPeerName = peerName
    }

    /// El otro iPhone no tiene el idioma descargado y manda su frase sin traducir: se traduce
    /// aquí (este iPhone tiene los dos idiomas: traduce los de su dueño), se dice en voz alta y se
    /// le devuelve la traducción para su chat. Si aquí tampoco se puede, se ve sin traducir.
    private func translateForPeer(_ original: String, direction: TranslationDirection) {
        print("[Traductor] Dos iPhones: el otro pide traducir una frase")
        Task {
            do {
                let translation = try await TranslationBridge.translate(original, direction: direction, language: .current)
                exchanges.append(ConversationExchange(
                    original: original,
                    translation: translation,
                    direction: direction,
                    speaker: .other
                ))
                speak(translation, in: direction)
                link.send(PeerMessage(kind: .translated, speakerDirection: direction, original: original, translation: translation))
            } catch {
                exchanges.append(ConversationExchange(
                    original: original,
                    translation: "(sin traducir)",
                    direction: direction,
                    speaker: .other
                ))
                // Para que el otro no se quede en "Traduciendo…".
                link.send(PeerMessage(kind: .translated, speakerDirection: direction, original: original, translation: "(sin traducir)"))
                lastError = "Ninguno de los dos iPhones tiene descargado el \(ForeignLanguage.current.name). Descárgalo tocando \(ForeignLanguage.current.shortName) → ES en la pantalla principal."
            }
        }
    }

    // MARK: - Escuchar al dueño

    /// Botón del micro en "Siempre escuchando": silenciar o volver a escuchar al dueño. El audio
    /// sigue en marcha para oír al otro.
    func toggleMic() {
        guard isRunning else {
            startAudio()
            return
        }
        setMic(on: !isMicOn)
    }

    /// "Mantener para hablar": empieza a escuchar al pulsar.
    func beginHold() {
        guard holdToTalk, isRunning, !isHolding else { return }
        isHolding = true
        setMic(on: true)
    }

    /// Al soltar se sigue escuchando medio segundo (el reconocedor va un poco por detrás de la
    /// voz: sin esto se perdían las últimas palabras) y luego se cierra la frase y se silencia.
    func endHold() {
        guard isHolding else { return }
        isHolding = false
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard holdToTalk, !isHolding else { return }
            setMic(on: false)
        }
    }

    /// Silenciar = no pasarle audio al motor y suspender su reconocimiento (lo dicho a medias se
    /// traduce y se envía). Activar = reconocimiento nuevo, desde cero.
    private func setMic(on: Bool) {
        guard isMicOn != on else { return }
        isMicOn = on
        print("[Traductor] Dos iPhones: micro \(on ? "activado" : "silenciado")")
        if on {
            inputRouter.setMode(.main)
            if holdToTalk {
                engine?.resumeListening()
            } else {
                // "Siempre escuchando": el reconocedor se reanuda cuando la puerta oiga voz
                // cercana (empieza en "silencio").
                gate?.requestReset()
            }
        } else {
            inputRouter.setMode(.muted)
            engine?.suspendListening()
            transcript = ""
            isTranslating = false
        }
    }

    private func startAudio() {
        guard !isRunning else { return }
        isRunning = true
        // En "Mantener para hablar" el micro empieza silenciado.
        isMicOn = !holdToTalk
        lastError = nil
        // Este iPhone no dice sus propias traducciones: las dice el otro.
        let engine = EngineConfiguration.makeEngine(direction: myDirection, speaksTranslation: false)
        let audio = AudioEngineManager()
        self.engine = engine
        self.audio = audio
        inputRouter.setMainEngine(engine)
        inputRouter.setMode(isMicOn ? .main : .muted)
        let gate = VoiceActivityGate(sensitivity: .nearVoiceOnly)
        self.gate = gate
        gate.setBypass(holdToTalk)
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
        // Si iOS para el motor de audio (cambio de ruta, llamada…), se reinicia: antes no se
        // hacía en este modo y el micro se quedaba mudo sin avisar (bug 22/10/2026).
        audio.onConfigurationChange = { [weak self] in
            self?.restartAudio()
        }
        Task {
            do {
                try await AudioSessionConfigurator.activate()
                guard self.audio === audio else { return }
                try await Task.detached(priority: .userInitiated) {
                    try audio.start()
                }.value
                guard self.audio === audio else {
                    audio.stop()
                    return
                }
                eventsTask = Task {
                    for await event in engine.events {
                        handle(event)
                    }
                }
                try await engine.start()
                // "Mantener para hablar": sin reconocer hasta que se pulse. "Siempre escuchando":
                // sin reconocer hasta que la puerta oiga voz cercana.
                if !isMicOn || (!holdToTalk && !gate.isSpeaking) {
                    engine.suspendListening()
                } else if !holdToTalk {
                    gate.markReady()
                }
            } catch {
                lastError = error.localizedDescription
                stopAudio()
            }
        }
    }

    private func voiceStarted(on gate: VoiceActivityGate) {
        guard self.gate === gate, !holdToTalk, isMicOn, let engine else { return }
        print("[Traductor] Dos iPhones: voz cercana → reconocedor activo")
        engine.resumeListening()
        gate.markReady()
    }

    private func voiceEnded(on gate: VoiceActivityGate) {
        guard self.gate === gate, !holdToTalk, isMicOn else { return }
        print("[Traductor] Dos iPhones: silencio → reconocedor en pausa")
        engine?.suspendListening()
    }

    private func restartAudio() {
        guard isRunning else { return }
        print("[Traductor] Dos iPhones: el sistema paró el audio, se reinicia")
        stopAudio()
        startAudio()
    }

    private func stopAudio() {
        guard isRunning else { return }
        isRunning = false
        isMicOn = false
        gate = nil
        inputRouter.setMainEngine(nil)
        eventsTask?.cancel()
        eventsTask = nil
        audio?.stop()
        audio = nil
        if let engine {
            Task { await engine.stop() }
        }
        engine = nil
        transcript = ""
        isTranslating = false
    }

    private func handle(_ event: TranslationEngineEvent) {
        switch event {
        case .partialTranscript(let text), .finalTranscript(let text):
            if transcript != text {
                transcript = text
            }
            if case .finalTranscript = event, !text.isEmpty {
                lastFinalText = text
            }
        case .translatedText(let source, let target, _):
            exchanges.append(ConversationExchange(
                original: source,
                translation: target,
                direction: myDirection,
                speaker: .me
            ))
            print("[Traductor] Dos iPhones: enviando frase")
            link.send(PeerMessage(kind: .phrase, speakerDirection: myDirection, original: source, translation: target))
            isTranslating = false
            transcript = ""
        case .stageLatency(let stage, _):
            if stage == .speechRecognition {
                isTranslating = true
            }
        case .failure(let error):
            // Este iPhone no puede traducir (idioma sin descargar): que lo traduzca el otro.
            if case .translationFailed = error, case .connected = link.status, let text = lastFinalText {
                lastFinalText = nil
                print("[Traductor] Dos iPhones: no se pudo traducir aquí, se pide al otro iPhone")
                lastError = "Tu iPhone no tiene descargado el \(ForeignLanguage.current.name): lo traduce el otro iPhone."
                link.send(PeerMessage(kind: .phrase, speakerDirection: myDirection, original: text, translation: nil))
                transcript = ""
                return
            }
            lastError = error.message
            isTranslating = false
        case .synthesizedAudio, .uncertainWords, .liveLanguage:
            break
        }
    }

    // MARK: - Decir lo que llega del otro iPhone

    /// La frase del otro, ya traducida a MI idioma, por mi audio (auriculares o altavoz). Mientras
    /// suena por el altavoz el micro no la recoge (protección contra eco de `AudioEngineManager`).
    private func speak(_ text: String, in peerDirection: TranslationDirection) {
        guard let audio else {
            // Sin audio en marcha (p. ej. tras un error): se lee igualmente en el chat.
            return
        }
        // La voz del idioma de destino de la frase del otro = mi idioma.
        let voice = OnDeviceEngine.cachedVoice(for: peerDirection)
        Self.synthesize(text, voice: voice, with: synthesizer, into: audio)
    }

    /// `nonisolated`: el callback de `write` llega en un hilo del sintetizador.
    ///
    /// `enqueue` se pasa al hilo principal: cambia el ritmo de reproducción (`timePitch`), y eso
    /// solo puede hacerse desde ahí (ver `AudioEngineManager.updateRate`). Antes se llamaba desde
    /// el hilo del sintetizador; sospechoso de que la app del otro iPhone se cerrara al recibir
    /// una frase y se cortara la conexión (27/10/2026). Se pasa una copia: el sintetizador puede
    /// reutilizar su búfer.
    private nonisolated static func synthesize(
        _ text: String,
        voice: AVSpeechSynthesisVoice?,
        with synthesizer: AVSpeechSynthesizer,
        into audio: AudioEngineManager
    ) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synthesizer.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0,
                  let copy = VoiceActivityGate.copy(pcm) else { return }
            nonisolated(unsafe) let playable = copy
            DispatchQueue.main.async {
                audio.enqueue(playable)
            }
        }
    }

    // MARK: - Terminar

    /// Sale del modo: avisa al otro, desconecta y guarda la conversación en el historial de este
    /// iPhone (cada uno guarda la suya).
    func end() {
        if case .connected = link.status {
            link.send(PeerMessage(kind: .bye))
        }
        stopAudio()
        link.stop()
        AudioSessionConfigurator.deactivate()
        UIApplication.shared.isIdleTimerDisabled = false
        conversationStore.save(exchanges, title: (conversationPeerName ?? peerName).map { "Con \($0)" })
        exchanges = []
        peerDirection = nil
        peerName = nil
        conversationPeerName = nil
        isAskingContinueOrNew = false
    }
}
