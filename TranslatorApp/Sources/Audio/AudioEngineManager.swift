import AVFoundation
import os

/// Un único `AVAudioEngine` para capturar el micrófono y reproducir el audio traducido.
///
/// Antes eran dos motores separados (captura y reproducción); uno gasta menos que dos y permite
/// saber desde la captura si en ese momento está sonando la traducción.
///
/// Eco: sin auriculares, el español que sale por el altavoz vuelve a entrar por el micrófono y el
/// reconocedor en inglés intenta transcribirlo. Se evita por software: mientras suena la
/// traducción por el altavoz, los buffers del micrófono no se pasan al reconocedor (ver
/// `isEchoGuardActive`). El procesado de voz de Apple (`setVoiceProcessingEnabled`) haría lo mismo
/// "de verdad", pero en dispositivo real dejó el micrófono muerto en cuanto se hablaba — ver
/// docs/MEJORAS.md §1.
///
/// Siempre se usa después de `AudioSessionConfigurator.activate()`, para que la entrada sea el
/// micrófono integrado y no el de los auriculares.
///
/// No aislado al main actor a propósito: el callback del tap llega en un hilo de audio en tiempo
/// real del sistema. Quien necesite tocar estado del main actor desde `onBuffer` tiene que saltar
/// explícitamente y no seguir usando el buffer después — ver docs/ARCHITECTURE.md.
nonisolated final class AudioEngineManager {
    /// Procesado de voz de Apple (cancelación de eco, supresión de ruido). DESACTIVADO: al
    /// activarlo, en el iPhone el micrófono dejaba de captar en cuanto se empezaba a hablar.
    /// Se deja el interruptor para volver a probarlo más adelante. Ver docs/MEJORAS.md §1.
    static let voiceProcessingEnabled = false

    /// Formato con el que se conecta el reproductor al mezclador. Las voces de
    /// `AVSpeechSynthesizer` suelen entregar mono a 22.050 Hz; si una voz entrega otro formato,
    /// `enqueue(_:)` lo convierte en vez de reconectar el grafo con el motor en marcha.
    private static let playbackFormat = AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1)!

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var converter: AVAudioConverter?
    private(set) var isRunning = false
    /// Si el procesado de voz se llegó a activar de verdad (puede fallar en algún dispositivo o
    /// ruta de audio; en ese caso se sigue sin él en vez de impedir la sesión).
    private(set) var isVoiceProcessingActive = false
    /// Si la salida es el altavoz del iPhone (sin auriculares): solo entonces hace falta la
    /// protección contra el eco. Se calcula al arrancar; un cambio de ruta recrea este objeto
    /// (`SessionViewModel.recoverPipeline()`), así que no hace falta seguirlo en vivo.
    private var outputIsSpeaker = false
    /// Buffers de traducción programados que aún no han terminado de sonar. Se toca desde el
    /// hilo del tap, el de los callbacks del reproductor y el main actor, de ahí el lock.
    private let pendingPlayback = OSAllocatedUnfairLock(initialState: 0)
    private var configurationObserver: NSObjectProtocol?

    /// Se invoca (en el main actor) si iOS para el motor por un cambio de configuración de audio
    /// (`AVAudioEngineConfigurationChange`). Sin reaccionar a esto, el micrófono se queda muerto
    /// sin ningún error visible.
    /// Hay que asignarlo antes de `start()`.
    var onConfigurationChange: (@MainActor @Sendable () -> Void)?

    /// Se invoca en un hilo de audio en tiempo real, una vez por buffer capturado.
    var onBuffer: ((AVAudioPCMBuffer, AVAudioTime) -> Void)?

    func start() throws {
        guard !isRunning else { return }
        let input = engine.inputNode
        // Tiene que activarse ANTES de leer el formato de entrada y de arrancar el motor: el
        // procesado de voz cambia el formato del nodo de entrada (normalmente a mono).
        if Self.voiceProcessingEnabled {
            isVoiceProcessingActive = (try? input.setVoiceProcessingEnabled(true)) != nil
        }
        outputIsSpeaker = AVAudioSession.sharedInstance().currentRoute.outputs
            .contains { $0.portType == .builtInSpeaker }
        let inputFormat = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, time in
            guard let self, !self.isEchoGuardActive else { return }
            self.onBuffer?(buffer, time)
        }
        // El micrófono NO se conecta al mezclador (se oiría a sí mismo por los auriculares): solo
        // el reproductor del audio traducido va hacia la salida.
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: Self.playbackFormat)
        engine.prepare()
        try engine.start()
        player.play()
        isRunning = true
        // Se copia el handler en vez de capturar `self` (no es Sendable) en el cierre del
        // observador, que Swift 6 trata como `@Sendable`.
        let handler = onConfigurationChange
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { _ in
            Task { @MainActor in handler?() }
        }
    }

    /// Mientras suena la traducción por el altavoz, el micrófono la captaría: se ignora lo que
    /// entra en ese rato. Con auriculares no hace falta y no se ignora nada (se puede seguir
    /// escuchando a la otra persona mientras suena la traducción).
    private var isEchoGuardActive: Bool {
        outputIsSpeaker && pendingPlayback.withLock { $0 } > 0
    }

    /// `onStartedPlaying` (opcional) recibe el instante en que este buffer EMPEZÓ a sonar. Se
    /// invoca desde un hilo interno del reproductor, no el main actor.
    func enqueue(
        _ buffer: AVAudioPCMBuffer,
        onStartedPlaying: (@Sendable (ContinuousClock.Instant) -> Void)? = nil
    ) {
        guard isRunning else { return }
        let playable = buffer.format == Self.playbackFormat ? buffer : convert(buffer)
        guard let playable else { return }
        let bufferDuration = Duration.seconds(Double(playable.frameLength) / playable.format.sampleRate)
        pendingPlayback.withLock { $0 += 1 }
        // `.dataPlayedBack` avisa cuando el buffer ya ha sonado entero (con la latencia de salida
        // incluida); restando lo que dura el buffer se obtiene cuándo empezó a sonar. Medirlo al
        // programarlo no serviría: puede quedar en cola detrás de frases anteriores.
        player.scheduleBuffer(playable, completionCallbackType: .dataPlayedBack) { [pendingPlayback] _ in
            pendingPlayback.withLock { $0 = max(0, $0 - 1) }
            onStartedPlaying?(ContinuousClock.now - bufferDuration)
        }
    }

    func stop() {
        guard isRunning else { return }
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
        }
        configurationObserver = nil
        engine.inputNode.removeTap(onBus: 0)
        player.stop()
        engine.stop()
        engine.disconnectNodeOutput(player)
        engine.detach(player)
        if isVoiceProcessingActive {
            try? engine.inputNode.setVoiceProcessingEnabled(false)
            isVoiceProcessingActive = false
        }
        converter = nil
        pendingPlayback.withLock { $0 = 0 }
        isRunning = false
    }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: Self.playbackFormat)
        }
        guard let converter else { return nil }
        let ratio = Self.playbackFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: Self.playbackFormat, frameCapacity: capacity) else {
            return nil
        }
        // Cada buffer se convierte como un flujo completo (`.endOfStream` + `reset()`), para que
        // el conversor no se guarde muestras del final esperando más datos que no van a llegar.
        converter.reset()
        // `convert` llama al bloque de forma síncrona dentro de esta misma función; estas
        // variables solo viven aquí, de ahí `nonisolated(unsafe)` (el compilador no puede saberlo).
        nonisolated(unsafe) var delivered = false
        nonisolated(unsafe) let source = buffer
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if delivered {
                inputStatus.pointee = .endOfStream
                return nil
            }
            delivered = true
            inputStatus.pointee = .haveData
            return source
        }
        guard status != .error, output.frameLength > 0 else { return nil }
        return output
    }
}
