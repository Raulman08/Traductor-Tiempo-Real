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

    /// En qué idioma habla el dueño de ESTE iPhone: `.spanishToEnglish` = habla español.
    var myDirection: TranslationDirection = .spanishToEnglish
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

    private let conversationStore: ConversationStore
    private var engine: (any TranslationEngine)?
    private var audio: AudioEngineManager?
    private var eventsTask: Task<Void, Never>?
    /// Silenciar el micro = no pasarle audio al motor (y suspender su reconocimiento).
    private let inputRouter = AudioInputRouter()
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
        link.start(displayName: displayName, direction: myDirection)
    }

    // MARK: - Conexión

    private func didConnect() {
        link.send(PeerMessage(kind: .hello, speakerDirection: myDirection))
        // La pantalla no se apaga sola mientras se conversa.
        UIApplication.shared.isIdleTimerDisabled = true
        startAudio()
    }

    private func receive(_ message: PeerMessage) {
        switch message.kind {
        case .hello:
            peerDirection = message.speakerDirection
        case .phrase:
            guard let original = message.original, let translation = message.translation else { return }
            let direction = message.speakerDirection ?? peerDirection ?? (myDirection == .spanishToEnglish ? .englishToSpanish : .spanishToEnglish)
            exchanges.append(ConversationExchange(
                original: original,
                translation: translation,
                direction: direction,
                speaker: .other
            ))
            speak(translation, in: direction)
        case .bye:
            peerLeft = true
            stopAudio()
        }
    }

    // MARK: - Escuchar al dueño

    /// Botón del micro: silenciar o volver a escuchar al dueño. El audio sigue en marcha para oír
    /// al otro.
    func toggleMic() {
        guard isRunning else {
            startAudio()
            return
        }
        isMicOn.toggle()
        if isMicOn {
            inputRouter.setMode(.main)
            engine?.resumeListening()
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
        isMicOn = true
        lastError = nil
        // Este iPhone no dice sus propias traducciones: las dice el otro.
        let engine = EngineConfiguration.makeEngine(direction: myDirection, speaksTranslation: false)
        let audio = AudioEngineManager()
        self.engine = engine
        self.audio = audio
        inputRouter.setMainEngine(engine)
        inputRouter.setMode(.main)
        audio.onBuffer = { [inputRouter] buffer, _ in
            inputRouter.route(buffer)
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
            } catch {
                lastError = error.localizedDescription
                stopAudio()
            }
        }
    }

    private func stopAudio() {
        guard isRunning else { return }
        isRunning = false
        isMicOn = false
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
        case .translatedText(let source, let target):
            exchanges.append(ConversationExchange(
                original: source,
                translation: target,
                direction: myDirection,
                speaker: .me
            ))
            link.send(PeerMessage(kind: .phrase, speakerDirection: myDirection, original: source, translation: target))
            isTranslating = false
            transcript = ""
        case .stageLatency(let stage, _):
            if stage == .speechRecognition {
                isTranslating = true
            }
        case .failure(let error):
            lastError = error.message
            isTranslating = false
        case .synthesizedAudio, .uncertainWords:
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
    /// `AudioEngineManager` está preparado para usarse desde varios hilos.
    private nonisolated static func synthesize(
        _ text: String,
        voice: AVSpeechSynthesisVoice?,
        with synthesizer: AVSpeechSynthesizer,
        into audio: AudioEngineManager
    ) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synthesizer.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { return }
            audio.enqueue(pcm)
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
        conversationStore.save(exchanges)
        exchanges = []
        peerDirection = nil
    }
}
