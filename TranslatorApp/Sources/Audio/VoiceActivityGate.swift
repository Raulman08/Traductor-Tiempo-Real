import Accelerate
import AVFoundation
import os

/// Puerta de voz (VAD) entre el micrófono y el reconocedor: el reconocedor de voz es lo que más
/// batería gasta y trabajaba también en los silencios, que en una conversación son buena parte
/// del tiempo. Con esto (batería, opción A de docs/MEJORAS.md):
///
/// - Se mide el volumen de cada búfer (RMS, muy barato con Accelerate) y se aprende el **ruido de
///   fondo**; es "voz" lo que suena claramente por encima.
/// - Tras `hangover` sin voz → `onSpeechEnd`: quien la usa suspende el reconocedor.
/// - Al empezar la voz → `onSpeechStart`: quien la usa reanuda el reconocedor y llama a
///   `markReady()`. Mientras tanto se guarda el audio, y al estar listo se le pasa primero el
///   último medio segundo de antes de la voz (`preRoll`): no se pierde el principio de la frase.
/// - `nearVoiceOnly` (modo de dos iPhones, "Siempre escuchando"): umbral más alto, para quedarse
///   con la voz del dueño hablándole a su iPhone y no con la de la otra persona a un metro.
///
/// `process(_:)` se llama en el hilo de audio en tiempo real; el estado de ese hilo solo se toca
/// desde ahí. Lo compartido con el main actor va en `shared`, con lock.
nonisolated final class VoiceActivityGate: @unchecked Sendable {
    enum Sensitivity: Sendable {
        case normal
        case nearVoiceOnly
    }

    /// Lo que se comparte entre el hilo de audio y el main actor.
    private struct Shared: Sendable {
        var isSpeaking = false
        /// El reconocedor ya está escuchando: se le puede pasar el audio.
        var isReady = false
        /// Sin puerta: todo pasa directo (p. ej. mientras se responde manteniendo el botón).
        var isBypassed = false
        /// Pedido desde el main actor: volver a "silencio" en el siguiente búfer.
        var resetRequested = false
        /// Última vez que se oyó voz. Para que la traducción no empiece a sonar por el altavoz
        /// mientras alguien sigue hablando (`heardVoice(within:)`).
        var lastVoiceAt: ContinuousClock.Instant?
    }

    /// A dónde va el audio cuando la puerta está abierta. Asignar antes de arrancar el audio.
    var sink: ((AVAudioPCMBuffer) -> Void)?
    var onSpeechStart: (@MainActor @Sendable () -> Void)?
    var onSpeechEnd: (@MainActor @Sendable () -> Void)?

    private let shared = OSAllocatedUnfairLock(initialState: Shared())
    /// Cuánto por encima del ruido de fondo y qué nivel mínimo (dBFS) cuentan como voz.
    private let marginDB: Float
    private let minimumDB: Float

    /// Silencio tras la última voz antes de cerrar la puerta (y pausar el reconocedor). 4 s: en
    /// una conversación normal, las pausas entre frases son más cortas, así que el reconocedor
    /// no se pausa entre ellas (cada reanudación arranca un reconocimiento nuevo, y eso es lo
    /// que se comía el principio de las frases); solo en los silencios largos, que es donde
    /// está el ahorro. Antes 1,5 s (22/10/2026).
    private static let hangover: Duration = .seconds(4)
    /// Audio de antes de la voz que se guarda para no perder el principio (antes 0,5 s).
    private static let preRollSeconds: Double = 1.0
    /// Tope de audio retenido mientras el reconocedor arranca.
    private static let maxPendingSeconds: Double = 4

    // Solo en el hilo de audio:
    private var noiseFloorDB: Float = -60
    private var loudBuffers = 0
    private var lastVoiceAt = ContinuousClock.now
    private var preRoll: [AVAudioPCMBuffer] = []
    private var pending: [AVAudioPCMBuffer] = []

    init(sensitivity: Sensitivity) {
        switch sensitivity {
        case .normal:
            marginDB = 12
            minimumDB = -55
        case .nearVoiceOnly:
            marginDB = 18
            minimumDB = -38
        }
    }

    // MARK: - Desde el main actor

    var isSpeaking: Bool { shared.withLock { $0.isSpeaking } }

    /// Si se ha oído voz en los últimos `interval`. Más fino que `isSpeaking`, que tarda
    /// `hangover` (4 s) en volver a silencio.
    func heardVoice(within interval: Duration) -> Bool {
        guard let last = shared.withLock({ $0.lastVoiceAt }) else { return false }
        return last.duration(to: .now) < interval
    }

    func markReady() {
        shared.withLock { $0.isReady = true }
    }

    func setBypass(_ bypass: Bool) {
        shared.withLock { $0.isBypassed = bypass }
    }

    /// Vuelve a "silencio" (en el siguiente búfer, en el hilo de audio).
    func requestReset() {
        shared.withLock {
            $0.resetRequested = true
            $0.isSpeaking = false
            $0.isReady = false
            $0.lastVoiceAt = nil
        }
    }

    // MARK: - Hilo de audio

    func process(_ buffer: AVAudioPCMBuffer) {
        let state = shared.withLock { (current: inout Shared) -> Shared in
            let copy = current
            current.resetRequested = false
            return copy
        }
        if state.resetRequested {
            loudBuffers = 0
            preRoll.removeAll()
            pending.removeAll()
        }
        if state.isBypassed {
            sink?(buffer)
            return
        }

        let level = Self.levelDB(buffer)
        let now = ContinuousClock.now
        let isLoud = level > max(noiseFloorDB + marginDB, minimumDB)
        if isLoud {
            loudBuffers += 1
            lastVoiceAt = now
            // Como al abrir la puerta: dos búferes seguidos, no un golpe suelto.
            if loudBuffers >= 2 {
                shared.withLock { $0.lastVoiceAt = now }
            }
        } else {
            loudBuffers = 0
        }

        guard state.isSpeaking else {
            if !isLoud {
                // Ruido de fondo: se adapta despacio al sitio (calle, casa, bar…).
                noiseFloorDB = min(-20, max(-80, noiseFloorDB * 0.97 + level * 0.03))
            }
            // Dos búferes seguidos (~40 ms) por encima, para no abrir con un golpe suelto.
            if loudBuffers >= 2 {
                shared.withLock { $0.isSpeaking = true; $0.isReady = false }
                pending = preRoll
                preRoll.removeAll()
                retain(buffer, into: &pending, limit: Self.maxPendingSeconds)
                notify(onSpeechStart)
            } else {
                retain(buffer, into: &preRoll, limit: Self.preRollSeconds)
            }
            return
        }

        if lastVoiceAt.duration(to: now) > Self.hangover {
            shared.withLock { $0.isSpeaking = false; $0.isReady = false }
            pending.removeAll()
            retain(buffer, into: &preRoll, limit: Self.preRollSeconds)
            notify(onSpeechEnd)
            return
        }

        if state.isReady {
            if !pending.isEmpty {
                pending.forEach { sink?($0) }
                pending.removeAll()
            }
            sink?(buffer)
        } else {
            retain(buffer, into: &pending, limit: Self.maxPendingSeconds)
        }
    }

    private func notify(_ handler: (@MainActor @Sendable () -> Void)?) {
        guard let handler else { return }
        Task { @MainActor in handler() }
    }

    /// Guarda una COPIA (el búfer del tap se reutiliza en cuanto vuelve el callback) y descarta
    /// lo más antiguo por encima de `limit` segundos.
    private func retain(_ buffer: AVAudioPCMBuffer, into list: inout [AVAudioPCMBuffer], limit: Double) {
        guard let copy = Self.copy(buffer) else { return }
        list.append(copy)
        var total = list.reduce(0.0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
        while total > limit, let first = list.first {
            total -= Double(first.frameLength) / first.format.sampleRate
            list.removeFirst()
        }
    }

    /// Volumen del búfer en dBFS (0 = máximo). Sin datos en coma flotante: se trata como voz
    /// (mejor dejar pasar que perder audio).
    private static func levelDB(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
        var rms: Float = 0
        vDSP_rmsqv(data[0], 1, &rms, vDSP_Length(buffer.frameLength))
        return 20 * log10(max(rms, 1e-7))
    }

    /// Copia independiente del búfer (también la usa `OnDeviceEngine` para su audio reciente).
    static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else {
            return nil
        }
        copy.frameLength = buffer.frameLength
        let channels = Int(buffer.format.channelCount)
        let frames = Int(buffer.frameLength)
        if let source = buffer.floatChannelData, let destination = copy.floatChannelData {
            for channel in 0..<channels {
                memcpy(destination[channel], source[channel], frames * MemoryLayout<Float>.size)
            }
        } else if let source = buffer.int16ChannelData, let destination = copy.int16ChannelData {
            for channel in 0..<channels {
                memcpy(destination[channel], source[channel], frames * MemoryLayout<Int16>.size)
            }
        } else {
            return nil
        }
        return copy
    }
}
