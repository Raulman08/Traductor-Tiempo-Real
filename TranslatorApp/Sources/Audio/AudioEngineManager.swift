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
/// Ritmo adaptativo: si se acumula audio traducido por sonar (alguien habla sin parar), el
/// reproductor acelera un poco (`AVAudioUnitTimePitch`, sin cambiar el tono de la voz) para no
/// quedarse cada vez más atrás, y vuelve a velocidad normal cuando la cola se vacía. Se hace aquí
/// y no en el sintetizador porque así acelera también lo que YA está en cola, y vale para
/// cualquier motor. Ver docs/MEJORAS.md §5.
///
/// Siempre se arranca después de `AudioSessionConfigurator.activate()`, para que la entrada sea el
/// micrófono integrado y no el de los auriculares.
///
/// No aislado al main actor a propósito: el callback del tap llega en un hilo de audio en tiempo
/// real del sistema. Quien necesite tocar estado del main actor desde `onBuffer` tiene que saltar
/// explícitamente y no seguir usando el buffer después — ver docs/ARCHITECTURE.md.
///
/// `@unchecked Sendable`: ya está pensado para usarse desde varios hilos (tap de audio, callbacks
/// del reproductor, main actor), y `start()` se llama fuera del hilo principal porque arrancar
/// `AVAudioEngine` puede tardar cientos de ms (ver `SessionViewModel.beginPipeline()`).
nonisolated final class AudioEngineManager: @unchecked Sendable {
    /// Procesado de voz de Apple (cancelación de eco, supresión de ruido). DESACTIVADO: al
    /// activarlo, en el iPhone el micrófono dejaba de captar en cuanto se empezaba a hablar.
    /// Se deja el interruptor para volver a probarlo más adelante. Ver docs/MEJORAS.md §1.
    static let voiceProcessingEnabled = false

    /// Formato con el que se conecta el reproductor al mezclador. Las voces de
    /// `AVSpeechSynthesizer` suelen entregar mono a 22.050 Hz; si una voz entrega otro formato,
    /// `enqueue(_:)` lo convierte en vez de reconectar el grafo con el motor en marcha.
    private static let playbackFormat = AVAudioFormat(standardFormatWithSampleRate: 22_050, channels: 1)!

    /// Umbrales del ritmo adaptativo: segundos de traducción en cola → velocidad. Más de 1,3x
    /// empieza a costar entenderlo.
    private static let speedSteps: [(backlogSeconds: Double, rate: Float)] = [(4, 1.3), (2, 1.15)]

    /// Lo que queda por sonar: cuántos buffers (para la protección contra eco) y cuántos segundos
    /// de audio (para el ritmo adaptativo).
    nonisolated private struct PlaybackQueue: Sendable {
        var buffers = 0
        var seconds: Double = 0
        /// Velocidad aplicada ahora mismo; se guarda aquí para que los callbacks del reproductor
        /// no tengan que leer el `timePitch` (ver `enqueue`).
        var rate: Float = 1
        /// Se marca ANTES de parar el reproductor: los callbacks que lleguen durante la parada
        /// no hacen nada.
        var isStopped = false
        /// Cuándo debería acabar de sonar lo programado, calculado con la duración de cada
        /// búfer. Respaldo del contador `buffers`, que depende de los avisos del reproductor: si
        /// uno se pierde, el contador no vuelve a 0 (bug 22/10/2026).
        var estimatedEnd: ContinuousClock.Instant?
    }

    /// Margen tras el final calculado: el eco de la sala, y que el reproductor va un poco por
    /// detrás de lo programado.
    private static let echoTail: Duration = .milliseconds(300)
    /// Como mucho, cuánto se fía del contador más allá del final calculado. Después se da por
    /// terminado aunque falte algún aviso.
    private static let counterTrustLimit: Duration = .milliseconds(1500)

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private var converter: AVAudioConverter?
    private(set) var isRunning = false
    /// Si el procesado de voz se llegó a activar de verdad (puede fallar en algún dispositivo o
    /// ruta de audio; en ese caso se sigue sin él en vez de impedir la sesión).
    private(set) var isVoiceProcessingActive = false
    /// Si la salida es el altavoz del iPhone (sin auriculares): solo entonces hace falta la
    /// protección contra el eco. Se calcula al arrancar; un cambio de ruta recrea este objeto
    /// (`SessionViewModel.recoverPipeline()`), así que no hace falta seguirlo en vivo.
    private(set) var outputIsSpeaker = false
    /// Traducción programada que aún no ha terminado de sonar. Se toca desde el hilo del tap, el
    /// de los callbacks del reproductor y el main actor, de ahí el lock.
    private let pendingPlayback = OSAllocatedUnfairLock(initialState: PlaybackQueue())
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
        // el reproductor del audio traducido va hacia la salida, pasando por el cambio de ritmo.
        engine.attach(player)
        engine.attach(timePitch)
        engine.connect(player, to: timePitch, format: Self.playbackFormat)
        engine.connect(timePitch, to: engine.mainMixerNode, format: Self.playbackFormat)
        Self.applyRate(1, to: timePitch)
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
    ///
    /// Antes dependía solo del contador de avisos del reproductor: si se perdía uno, el micro
    /// quedaba ignorado PARA SIEMPRE ("la app deja de oír el micro", sobre todo en el modo de dos
    /// iPhones sin auriculares, 22/10/2026). Ahora manda el final calculado.
    private var isEchoGuardActive: Bool {
        outputIsSpeaker && isPlayingOrJustPlayed
    }

    /// Suena algo (o acaba de sonar): según el final calculado, y el contador solo como mucho
    /// `counterTrustLimit` más allá de ese final.
    private var isPlayingOrJustPlayed: Bool {
        let (buffers, end) = pendingPlayback.withLock { ($0.buffers, $0.estimatedEnd) }
        guard let end else { return false }
        let now = ContinuousClock.now
        if now < end + Self.echoTail { return true }
        return buffers > 0 && now < end + Self.counterTrustLimit
    }

    /// Si queda traducción por sonar. Lo usa "Responder hablando" para saber cuándo ha terminado
    /// de sonar la respuesta y se puede volver a escuchar.
    var isPlaybackActive: Bool {
        isPlayingOrJustPlayed
    }

    private static func rate(forBacklog seconds: Double) -> Float {
        speedSteps.first { seconds >= $0.backlogSeconds }?.rate ?? 1
    }

    /// A velocidad normal se desactiva el efecto (`bypass`): así no añade latencia ni artefactos
    /// cuando no hace falta.
    private static func applyRate(_ rate: Float, to timePitch: AVAudioUnitTimePitch) {
        guard timePitch.rate != rate || timePitch.bypass != (rate == 1) else { return }
        timePitch.rate = rate
        timePitch.bypass = rate == 1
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
        let bufferSeconds = Double(playable.frameLength) / playable.format.sampleRate
        let backlog = pendingPlayback.withLock { queue in
            queue.buffers += 1
            queue.seconds += bufferSeconds
            // Final calculado: se suma detrás de lo que ya estuviera programado (a la velocidad
            // actual; si luego acelera, termina antes y el margen sobra un poco).
            let now = ContinuousClock.now
            let start = max(queue.estimatedEnd ?? now, now)
            queue.estimatedEnd = start + .seconds(bufferSeconds / Double(queue.rate))
            return queue.seconds
        }
        updateRate(forBacklog: backlog)
        // IMPORTANTE: este callback NO puede tocar el grafo de audio (`timePitch`, `player`,
        // `engine`). `player.stop()` (en `stop()`, hilo principal) dispara los callbacks de lo que
        // quedaba en cola y espera a que terminen; si uno de ellos toca el `timePitch` a la vez,
        // los dos hilos se bloquean entre sí y la app se queda congelada al pulsar Detener (bug
        // real, 21/10/2026). Por eso aquí solo se actualiza el contador, y el cambio de
        // velocidad se manda al hilo principal.
        // `AudioEngineManager` es `Sendable` (`@unchecked`): se puede capturar tal cual.
        let manager = self
        // `.dataPlayedBack` avisa cuando el buffer ya ha sonado entero (con la latencia de salida
        // incluida); restando lo que dura el buffer se obtiene cuándo empezó a sonar. Medirlo al
        // programarlo no serviría: puede quedar en cola detrás de frases anteriores.
        player.scheduleBuffer(playable, completionCallbackType: .dataPlayedBack) { [pendingPlayback] _ in
            let update = pendingPlayback.withLock { (queue: inout PlaybackQueue) -> (backlog: Double, rate: Float)? in
                guard !queue.isStopped else { return nil }
                queue.buffers = max(0, queue.buffers - 1)
                queue.seconds = max(0, queue.seconds - bufferSeconds)
                return (queue.seconds, queue.rate)
            }
            guard let update else { return }
            DispatchQueue.main.async {
                manager.updateRate(forBacklog: update.backlog)
            }
            // A velocidad acelerada el buffer dura menos de lo que indica su número de muestras.
            let playedSeconds = bufferSeconds / Double(update.rate)
            onStartedPlaying?(ContinuousClock.now - .seconds(playedSeconds))
        }
    }

    /// Solo desde el hilo principal (`enqueue` y el `DispatchQueue.main.async` de su callback),
    /// nunca desde los callbacks del reproductor — ver el comentario en `enqueue`.
    private func updateRate(forBacklog backlog: Double) {
        guard isRunning else { return }
        let rate = Self.rate(forBacklog: backlog)
        pendingPlayback.withLock { $0.rate = rate }
        Self.applyRate(rate, to: timePitch)
    }

    func stop() {
        guard isRunning else { return }
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
        }
        configurationObserver = nil
        engine.inputNode.removeTap(onBus: 0)
        // Antes de `player.stop()`: los callbacks que dispara la parada salen sin hacer nada.
        pendingPlayback.withLock { $0.isStopped = true }
        player.stop()
        engine.stop()
        engine.disconnectNodeOutput(player)
        engine.disconnectNodeOutput(timePitch)
        engine.detach(player)
        engine.detach(timePitch)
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
