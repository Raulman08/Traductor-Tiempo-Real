import Accelerate
import AVFoundation
import Foundation
@preconcurrency import WhisperKit

/// El modelo de Whisper (reconocimiento de voz para los idiomas que Apple no reconoce, 04/11/2026):
/// uno para toda la app, se descarga una vez y funciona sin conexión. "small": equilibrio entre
/// calidad y tamaño; su calidad en tagalo está por probar en el iPhone.
actor WhisperModelStore {
    static let shared = WhisperModelStore()

    private static let variant = "openai_whisper-small"
    private static let folderKey = "whisper.modelFolder"

    private var kit: WhisperKit?
    /// La carga en curso: la comparten el arranque y las frases que lleguen mientras tanto.
    private var loading: Task<Void, Error>?

    var isLoaded: Bool { kit != nil }

    /// La carpeta se guarda relativa a Documents: su ruta completa cambia al reinstalar la app.
    private nonisolated static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private nonisolated static var folder: URL? {
        guard let relative = UserDefaults.standard.string(forKey: folderKey) else { return nil }
        let url = documents.appendingPathComponent(relative)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    nonisolated static var isDownloaded: Bool { folder != nil }

    func download(progress: (@Sendable (Progress) -> Void)? = nil) async throws {
        if Self.isDownloaded { return }
        let url = try await WhisperKit.download(variant: Self.variant, progressCallback: progress)
        // Por el nombre de la carpeta y no comparando rutas: la misma carpeta puede venir escrita
        // como /var/… o /private/var/….
        guard let range = url.path.range(of: "/Documents/") else {
            throw TranslationEngineError.recognitionFailed(String(localized: "El modelo de voz se ha descargado en un sitio inesperado."))
        }
        UserDefaults.standard.set(String(url.path[range.upperBound...]), forKey: Self.folderKey)
    }

    func transcribe(_ samples: [Float], languageCode: String) async throws -> String {
        let options = DecodingOptions(
            task: .transcribe,
            language: languageCode,
            usePrefillPrompt: true,
            detectLanguage: false,
            skipSpecialTokens: true,
            withoutTimestamps: true
        )
        let results = try await loadedKit().transcribe(audioArray: samples, decodeOptions: options)
        return results.map { $0.text }.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Carga el modelo si hace falta. La primera vez, el iPhone lo prepara para su chip y puede
    /// tardar bastante.
    func prepare() async throws {
        if kit != nil { return }
        let task = loading ?? Task { try await self.load() }
        loading = task
        do {
            try await task.value
        } catch {
            loading = nil
            throw error
        }
    }

    private func load() async throws {
        try await download()
        guard let folder = Self.folder else {
            throw TranslationEngineError.recognitionFailed(String(localized: "No se encuentra el modelo de voz."))
        }
        let start = ContinuousClock.now
        kit = try await WhisperKit(WhisperKitConfig(
            modelFolder: folder.path,
            verbose: false,
            load: true,
            download: false
        ))
        print("[Traductor] Whisper: modelo cargado en \(start.duration(to: .now))")
    }

    private func loadedKit() async throws -> WhisperKit {
        try await prepare()
        guard let kit else {
            throw TranslationEngineError.recognitionFailed(String(localized: "No se encuentra el modelo de voz."))
        }
        return kit
    }
}

/// Reúne el audio del micrófono en frases: pasa a 16 kHz mono (lo que pide Whisper) y corta tras
/// `silenceToClose` de silencio. Todo en su cola: `submit` llega del hilo de audio.
nonisolated final class PhraseAudioCollector: @unchecked Sendable {
    struct Phrase: Sendable {
        let samples: [Float]
        let duration: Duration
        /// Cuánto hace que acabó la voz al entregarla.
        let trailingSilence: Duration
    }

    private static let sampleRate = 16_000.0
    private static let silenceToClose = 0.8
    private static let maxPhraseSeconds = 20.0
    private static let preRollSeconds = 0.3
    private static let minimumPhraseSeconds = 0.3
    /// Durante una frase, es silencio lo que queda tanto por debajo de lo más alto de esa frase.
    /// Sin esto, con ruido de fondo por encima del umbral inicial no se cerraba hasta los 20 s:
    /// el ruido de fondo solo se aprende fuera de las frases, y solo si ya queda bajo el umbral.
    private static let dropFromPeakDB: Float = 20

    private let queue = DispatchQueue(label: "com.example.traductor.whisper-audio", qos: .userInitiated)
    private let format = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: PhraseAudioCollector.sampleRate,
        channels: 1,
        interleaved: false
    )!
    private let onPhrase: @Sendable (Phrase) -> Void

    // Solo en `queue`:
    private var converter: AVAudioConverter?
    private var isAccepting = true
    private var samples: [Float] = []
    private var preRoll: [Float] = []
    private var isSpeaking = false
    private var loudChunks = 0
    private var silentSamples = 0
    private var noiseFloorDB: Float = -60
    /// Lo más alto de la frase en curso.
    private var peakDB: Float = -160

    init(onPhrase: @escaping @Sendable (Phrase) -> Void) {
        self.onPhrase = onPhrase
    }

    func submit(_ buffer: AVAudioPCMBuffer) {
        // Copia: el búfer del micro se reutiliza en cuanto vuelve el callback.
        guard let copy = VoiceActivityGate.copy(buffer) else { return }
        nonisolated(unsafe) let owned = copy
        queue.async { [self] in
            guard isAccepting, let chunk = convert(owned) else { return }
            handle(chunk)
        }
    }

    /// Cierra lo que haya sin esperar al silencio (Responder, pausa). `accepting: false` además
    /// deja de escuchar hasta `resume()`.
    func flush(accepting: Bool) {
        queue.async { [self] in
            closePhrase(trailingSilence: 0)
            isAccepting = accepting
        }
    }

    func resume() {
        queue.async { [self] in
            isAccepting = true
        }
    }

    private func handle(_ chunk: [Float]) {
        var rms: Float = 0
        vDSP_rmsqv(chunk, 1, &rms, vDSP_Length(chunk.count))
        let level = 20 * log10(max(rms, 1e-7))
        let isLoud = level > max(noiseFloorDB + 12, -55)
        loudChunks = isLoud ? loudChunks + 1 : 0

        guard isSpeaking else {
            if !isLoud {
                noiseFloorDB = min(-20, max(-80, noiseFloorDB * 0.97 + level * 0.03))
            }
            if loudChunks >= 2 {
                isSpeaking = true
                peakDB = level
                samples = preRoll + chunk
                preRoll = []
                silentSamples = 0
            } else {
                preRoll += chunk
                let limit = Int(Self.preRollSeconds * Self.sampleRate)
                if preRoll.count > limit {
                    preRoll.removeFirst(preRoll.count - limit)
                }
            }
            return
        }
        samples += chunk
        peakDB = max(peakDB, level)
        let isVoice = isLoud && level > peakDB - Self.dropFromPeakDB
        silentSamples = isVoice ? 0 : silentSamples + chunk.count
        let silence = Double(silentSamples) / Self.sampleRate
        if silence >= Self.silenceToClose || Double(samples.count) / Self.sampleRate >= Self.maxPhraseSeconds {
            closePhrase(trailingSilence: silence)
        }
    }

    private func closePhrase(trailingSilence: Double) {
        defer {
            samples = []
            isSpeaking = false
            loudChunks = 0
            silentSamples = 0
            peakDB = -160
        }
        let seconds = Double(samples.count) / Self.sampleRate
        guard isSpeaking, seconds >= Self.minimumPhraseSeconds else { return }
        onPhrase(Phrase(samples: samples, duration: .seconds(seconds), trailingSilence: .seconds(trailingSilence)))
    }

    /// Conversor continuo, como en `SpeechAnalyzerEngine.convert`.
    private func convert(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let converter else { return nil }
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded(.up)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var delivered = false
        nonisolated(unsafe) let source = buffer
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if delivered {
                inputStatus.pointee = .noDataNow
                return nil
            }
            delivered = true
            inputStatus.pointee = .haveData
            return source
        }
        guard status != .error, output.frameLength > 0, let data = output.floatChannelData else { return nil }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(output.frameLength)))
    }
}

/// Motor para cuando se habla un idioma que Apple no reconoce (tagalo): reconoce con Whisper y
/// traduce y habla por los mismos caminos que los demás. A diferencia de `SpeechAnalyzerEngine`,
/// **no da texto mientras se habla**: la frase sale entera al callarse.
@MainActor
final class WhisperEngine: TranslationEngine {
    let events: AsyncStream<TranslationEngineEvent>
    private nonisolated let continuation: AsyncStream<TranslationEngineEvent>.Continuation
    private nonisolated let direction: TranslationDirection
    private let speaksTranslation: Bool
    private nonisolated(unsafe) let synthesizer = AVSpeechSynthesizer()
    private nonisolated let collector: PhraseAudioCollector
    /// Las frases, de una en una y en orden.
    private var lastPhrase: Task<Void, Never>?

    init(direction: TranslationDirection, speaksTranslation: Bool = true) {
        self.direction = direction
        self.speaksTranslation = speaksTranslation
        let (events, continuation) = AsyncStream<TranslationEngineEvent>.makeStream()
        self.events = events
        self.continuation = continuation
        nonisolated(unsafe) var deliver: (@Sendable (PhraseAudioCollector.Phrase) -> Void)?
        collector = PhraseAudioCollector { deliver?($0) }
        deliver = { [weak self] phrase in
            Task { @MainActor in self?.enqueue(phrase) }
        }
    }

    deinit {
        continuation.finish()
    }

    func start() async throws {
        if !WhisperModelStore.isDownloaded {
            continuation.yield(.failure(.recognitionFailed(String(localized: "Descargando el modelo de voz (solo la primera vez)…"))))
        }
        do {
            try await WhisperModelStore.shared.download()
        } catch {
            throw TranslationEngineError.recognitionFailed(error.localizedDescription)
        }
        // Sin esperarla aquí: mientras carga ya se puede hablar, y las frases se ponen a la cola.
        lastPhrase = Task { await prepareModel() }
    }

    /// Lo avisa en pantalla: sin esto, la primera frase parecía no hacer nada.
    private func prepareModel() async {
        guard !(await WhisperModelStore.shared.isLoaded) else { return }
        continuation.yield(.partialTranscript(String(localized: "Preparando el modelo de voz… la primera vez puede tardar unos minutos")))
        do {
            try await WhisperModelStore.shared.prepare()
            continuation.yield(.partialTranscript(""))
        } catch {
            print("[Traductor] Whisper: no se pudo cargar el modelo: \(error)")
            continuation.yield(.partialTranscript(""))
            continuation.yield(.failure(.recognitionFailed(error.localizedDescription)))
        }
    }

    func stop() async {
        collector.flush(accepting: false)
        await lastPhrase?.value
    }

    nonisolated func submit(_ buffer: AVAudioPCMBuffer) {
        collector.submit(buffer)
    }

    func finishSpeaking() {
        collector.flush(accepting: true)
    }

    func suspendListening() {
        collector.flush(accepting: false)
    }

    func resumeListening() {
        collector.resume()
    }

    private func enqueue(_ phrase: PhraseAudioCollector.Phrase) {
        let phraseEndedAt = ContinuousClock.now - phrase.trailingSilence
        let previous = lastPhrase
        lastPhrase = Task {
            await previous?.value
            await process(phrase, phraseEndedAt: phraseEndedAt)
        }
    }

    private func process(_ phrase: PhraseAudioCollector.Phrase, phraseEndedAt: ContinuousClock.Instant) async {
        continuation.yield(.stageLatency(.capture, phrase.duration))
        continuation.yield(.partialTranscript("…"))
        let text: String
        let languageCode = direction.sourceLanguage.modelLanguageCode
        let transcribeStart = ContinuousClock.now
        do {
            let heard = try await WhisperModelStore.shared.transcribe(phrase.samples, languageCode: languageCode)
            print("[Traductor] Whisper \(languageCode): \(phrase.duration) de audio, \(transcribeStart.duration(to: .now)) → \"\(heard)\"")
            text = Self.cleaned(heard)
        } catch {
            print("[Traductor] Whisper \(languageCode): error: \(error)")
            continuation.yield(.partialTranscript(""))
            continuation.yield(.failure(.recognitionFailed(error.localizedDescription)))
            return
        }
        guard !text.isEmpty else {
            continuation.yield(.partialTranscript(""))
            return
        }
        continuation.yield(.stageLatency(.speechRecognition, phraseEndedAt.duration(to: .now)))
        continuation.yield(.finalTranscript(text))
        let translateStart = ContinuousClock.now
        do {
            let translated = try await TranslationBridge.bridge(for: direction).translate(text)
            continuation.yield(.stageLatency(.translation, translateStart.duration(to: .now)))
            continuation.yield(.translatedText(source: text, target: translated, direction: direction))
            // Sin voz en ese idioma, solo texto: la voz por defecto lo leería con otro acento.
            if speaksTranslation, direction.targetLanguage.hasVoice, let voice = OnDeviceEngine.cachedVoice(for: direction) {
                synthesize(translated, voice: voice, phraseEndedAt: phraseEndedAt)
            }
        } catch {
            print("[Traductor] Whisper: no se pudo traducir: \(error)")
            continuation.yield(.failure(.translationFailed(error.localizedDescription)))
        }
    }

    /// Whisper, ante silencio o ruido, escribe cosas como "[Music]" o "(applause)": no son frases.
    private static func cleaned(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first, !"[(♪".contains(first), trimmed.contains(where: { $0.isLetter }) else { return "" }
        return trimmed
    }

    /// `nonisolated`, como en los otros motores: el sintetizador llama al cierre desde su propio
    /// hilo, y un cierre del main actor cerraría la app al comprobar el hilo.
    nonisolated private func synthesize(_ text: String, voice: AVSpeechSynthesisVoice, phraseEndedAt: ContinuousClock.Instant) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let continuation = continuation
        let direction = direction
        let synthesisStart = ContinuousClock.now
        nonisolated(unsafe) var reported = false
        synthesizer.write(utterance) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { return }
            let isFirst = !reported
            if isFirst {
                reported = true
                continuation.yield(.stageLatency(.speechSynthesis, synthesisStart.duration(to: .now)))
            }
            continuation.yield(.synthesizedAudio(pcm, phraseEndedAt: isFirst ? phraseEndedAt : nil, direction: direction))
        }
    }
}
