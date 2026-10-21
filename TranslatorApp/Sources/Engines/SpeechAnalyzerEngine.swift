import AVFoundation
import Speech

/// Igual que `OnDeviceEngine` (todo en el iPhone, sin coste), pero reconoce el inglés con
/// `SpeechAnalyzer` + `SpeechTranscriber` (iOS 26) en vez de `SFSpeechRecognizer`. La
/// traducción y la síntesis son las mismas (`SpanishSpeechOutput`).
///
/// Por qué (paso 6 de docs/MEJORAS.md):
/// - Sin el límite de ~1 minuto de `SFSpeechRecognizer`: no hace falta renovar cada 50 s.
/// - No se reinicia el reconocimiento tras cada frase (en `OnDeviceEngine` se cierra y se abre
///   uno nuevo, y en ese arranque en frío se pueden perder las primeras palabras de la frase
///   siguiente): aquí es un único flujo continuo durante toda la sesión.
/// - Distingue resultados provisionales ("volatile", pueden cambiar) de definitivos
///   ("final"): solo se traduce texto definitivo, nunca uno que el reconocedor vaya a corregir.
///
/// **Desactivado** (`EngineConfiguration.preferSpeechAnalyzer = false`): en el iPhone iba lento y
/// bloqueó la app. Ver docs/MEJORAS.md §6.
///
/// Se elige en `EngineConfiguration`. Pendiente: el glosario (`contextualStrings`) todavía no se
/// aplica en este motor.
@available(iOS 26.0, *)
@MainActor
final class SpeechAnalyzerEngine: TranslationEngine {
    let events: AsyncStream<TranslationEngineEvent>
    /// `nonisolated(unsafe)`: se usa en `deinit` (no aislado), y `yield`/`finish` están
    /// documentados como seguros desde cualquier hilo.
    private nonisolated(unsafe) let continuation: AsyncStream<TranslationEngineEvent>.Continuation
    private let output: SpanishSpeechOutput

    private var analyzer: SpeechAnalyzer?
    private var resultsTask: Task<Void, Never>?
    private var segmentTask: Task<Void, Never>?

    /// Escritos en `start()` (main actor) antes de que tenga sentido recibir audio, y leídos en
    /// `submit(_:)` desde el hilo de audio en tiempo real. `yield` de `AsyncStream.Continuation`
    /// es seguro desde cualquier hilo; el compilador no puede verificar el resto, de ahí
    /// `nonisolated(unsafe)`.
    private nonisolated(unsafe) var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private nonisolated(unsafe) var analyzerFormat: AVAudioFormat?
    /// Solo se toca desde el hilo de audio (`submit(_:)`).
    private nonisolated(unsafe) var converter: AVAudioConverter?

    /// Texto definitivo de la frase en curso, aún sin mandar a traducir.
    private var finalizedText = ""
    /// Lo que el reconocedor está oyendo ahora mismo y todavía puede cambiar.
    private var volatileText = ""
    private var segmentStart: ContinuousClock.Instant?
    /// Última vez que llegó texto (provisional o definitivo): la mejor aproximación a "cuándo
    /// terminó de hablar la persona", igual que `lastUpdateTime` en `OnDeviceEngine`.
    private var lastSpeechAt: ContinuousClock.Instant = .now

    init() {
        (events, continuation) = AsyncStream.makeStream()
        output = SpanishSpeechOutput(continuation: continuation)
    }

    deinit {
        continuation.finish()
    }

    func start() async throws {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else {
            throw TranslationEngineError.recognitionFailed(
                "El reconocimiento de voz en inglés no está disponible en este dispositivo."
            )
        }
        let transcriber = SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: [.volatileResults],
            attributeOptions: []
        )
        // El modelo de inglés se descarga una vez; las siguientes sesiones ya lo tienen.
        if let installation = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            continuation.yield(.failure(.recognitionFailed("Descargando el modelo de voz en inglés (solo la primera vez)…")))
            try await installation.downloadAndInstall()
        }

        analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        let (inputSequence, builder) = AsyncStream<AnalyzerInput>.makeStream()
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.analyzer = analyzer

        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    self?.handle(text: String(result.text.characters), isFinal: result.isFinal)
                }
            } catch {
                self?.continuation.yield(.failure(.recognitionFailed(error.localizedDescription)))
            }
        }
        try await analyzer.start(inputSequence: inputSequence)
        // Último: a partir de aquí `submit(_:)` empieza a pasar audio.
        inputBuilder = builder
    }

    func stop() async {
        segmentTask?.cancel()
        segmentTask = nil
        inputBuilder?.finish()
        inputBuilder = nil
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        resultsTask?.cancel()
        resultsTask = nil
        analyzer = nil
    }

    nonisolated func submit(_ buffer: AVAudioPCMBuffer) {
        guard let inputBuilder, let analyzerFormat, let converted = convert(buffer, to: analyzerFormat) else {
            return
        }
        inputBuilder.yield(AnalyzerInput(buffer: converted))
    }

    /// Siempre devuelve un buffer NUEVO: el del tap lo reutiliza `AVAudioEngine` en cuanto
    /// vuelve el callback, y el analizador lo lee más tarde (es asíncrono). Además el analizador
    /// suele pedir otro formato (16 kHz mono) que el del micrófono (44,1/48 kHz).
    ///
    /// El conversor se mantiene entre buffers (`.noDataNow`, no `.endOfStream`): esto es un flujo
    /// continuo, y así no se pierden ni se repiten muestras entre un buffer y el siguiente.
    nonisolated private func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let converter else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        // `convert` llama al bloque de forma síncrona dentro de esta misma función; estas
        // variables solo viven aquí, de ahí `nonisolated(unsafe)` (el compilador no puede saberlo).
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
        guard status != .error, output.frameLength > 0 else { return nil }
        return output
    }

    /// Los resultados no son acumulativos como en `SFSpeechRecognizer`: llega un trozo
    /// definitivo, y luego resultados provisionales del trozo siguiente que se van sustituyendo
    /// entre sí hasta que también se vuelve definitivo.
    private func handle(text: String, isFinal: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            if segmentStart == nil { segmentStart = .now }
            lastSpeechAt = .now
        }
        if isFinal {
            if !trimmed.isEmpty {
                finalizedText = finalizedText.isEmpty ? trimmed : finalizedText + " " + trimmed
            }
            volatileText = ""
        } else {
            volatileText = trimmed
        }
        continuation.yield(.partialTranscript([finalizedText, volatileText].filter { !$0.isEmpty }.joined(separator: " ")))

        // Mientras haya texto provisional la persona sigue hablando (o el reconocedor no ha
        // decidido aún): no se cierra la frase. Solo con todo definitivo se espera la pausa,
        // más corta si termina en punto o interrogación (`PhrasePause`, igual que el otro motor).
        segmentTask?.cancel()
        guard volatileText.isEmpty, !finalizedText.isEmpty else { return }
        let pause = PhrasePause.before(committing: finalizedText)
        segmentTask = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            self?.commitSegment()
        }
    }

    private func commitSegment() {
        segmentTask = nil
        let text = finalizedText
        finalizedText = ""
        guard !text.isEmpty else { return }
        let now = ContinuousClock.now
        if let segmentStart {
            // Mismo significado que en `OnDeviceEngine`: "capture" = lo que duró la frase
            // hablada; "speechRecognition" = desde la última palabra hasta cerrar la frase (aquí
            // incluye lo que tarda el reconocedor en dar el texto por definitivo + la pausa).
            continuation.yield(.stageLatency(.capture, segmentStart.duration(to: lastSpeechAt)))
            continuation.yield(.stageLatency(.speechRecognition, lastSpeechAt.duration(to: now)))
        }
        segmentStart = nil
        continuation.yield(.finalTranscript(text))
        output.translateAndSpeak(text, phraseEndedAt: lastSpeechAt)
    }
}
