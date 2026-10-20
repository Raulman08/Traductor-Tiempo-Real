import AVFoundation

/// Un único `AVAudioEngine` para capturar el micrófono y reproducir el audio traducido.
///
/// Antes eran dos motores separados (captura y reproducción). Juntarlos en uno es requisito de la
/// cancelación de eco: el procesado de voz de Apple (`setVoiceProcessingEnabled`) necesita ver en
/// el mismo motor lo que sale por el altavoz para poder restarlo de lo que entra por el micrófono.
/// Sin eso, sin auriculares, el español que sale por el altavoz vuelve a entrar por el micrófono y
/// el reconocedor en inglés intenta transcribirlo. Además, un motor gasta menos que dos.
///
/// Siempre se usa después de `AudioSessionConfigurator.activate()`, para que la entrada sea el
/// micrófono integrado y no el de los auriculares.
///
/// No aislado al main actor a propósito: el callback del tap llega en un hilo de audio en tiempo
/// real del sistema. Quien necesite tocar estado del main actor desde `onBuffer` tiene que saltar
/// explícitamente y no seguir usando el buffer después — ver docs/ARCHITECTURE.md.
nonisolated final class AudioEngineManager {
    /// Interruptor para comparar en dispositivo real con y sin procesado de voz: el control de
    /// ganancia y la supresión de ruido de Apple ayudan con el eco y el ruido ambiente, pero
    /// podrían empeorar el reconocimiento de alguien que habla lejos. Ver docs/MEJORAS.md §1.
    static let voiceProcessingEnabled = true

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
        let inputFormat = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, time in
            self?.onBuffer?(buffer, time)
        }
        // El micrófono NO se conecta al mezclador (se oiría a sí mismo por los auriculares): solo
        // el reproductor del audio traducido va hacia la salida.
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: Self.playbackFormat)
        engine.prepare()
        try engine.start()
        player.play()
        isRunning = true
    }

    func enqueue(_ buffer: AVAudioPCMBuffer) {
        guard isRunning else { return }
        if buffer.format == Self.playbackFormat {
            player.scheduleBuffer(buffer)
        } else if let converted = convert(buffer) {
            player.scheduleBuffer(converted)
        }
    }

    func stop() {
        guard isRunning else { return }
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
