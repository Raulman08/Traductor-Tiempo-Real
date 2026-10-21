import AVFoundation
import Speech

/// Translation engine that runs entirely on the iPhone with Apple's Speech, Translation and
/// AVSpeechSynthesizer frameworks. No network calls, no cost, works offline once the on-device
/// speech model is downloaded.
@MainActor
final class OnDeviceEngine: TranslationEngine {
    let events: AsyncStream<TranslationEngineEvent>
    /// `nonisolated(unsafe)`: se usa en `deinit` (no aislado), y `yield`/`finish` están
    /// documentados como seguros desde cualquier hilo.
    private nonisolated(unsafe) let continuation: AsyncStream<TranslationEngineEvent>.Continuation
    /// Traducción + síntesis, compartidas con `SpeechAnalyzerEngine`.
    private let output: SpanishSpeechOutput

    // Recreado en cada `start()` en vez de reusarse entre sesiones: `SFSpeechRecognizer` es
    // conocido por volverse poco fiable (deja de invocar al resultHandler) si se reutiliza la
    // misma instancia a través de varios ciclos parar/iniciar.
    private var recognizer: SFSpeechRecognizer?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var renewalTask: Task<Void, Never>?
    private var segmentTask: Task<Void, Never>?
    private var pendingText = ""
    private var segmentStart: ContinuousClock.Instant?
    private var lastUpdateTime: ContinuousClock.Instant = .now

    /// Leído desde `submit(_:)` en el hilo de audio en tiempo real, escrito desde el main actor
    /// en `beginRecognition()`/`endRecognition()`. `append(_:)` de
    /// `SFSpeechAudioBufferRecognitionRequest` está documentado como seguro desde cualquier hilo;
    /// `nonisolated(unsafe)` es necesario porque el compilador no puede verificar eso por sí solo.
    private nonisolated(unsafe) var request: SFSpeechAudioBufferRecognitionRequest?

    init() {
        (events, continuation) = AsyncStream.makeStream()
        output = SpanishSpeechOutput(continuation: continuation)
    }

    func start() async throws {
        let authStatus = await requestAuthorization()
        guard authStatus == .authorized else {
            throw TranslationEngineError.recognitionFailed(
                "Permiso de reconocimiento de voz denegado. Actívalo en Ajustes → Privacidad."
            )
        }
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recognizer, recognizer.isAvailable else {
            throw TranslationEngineError.recognitionFailed(
                "El reconocimiento de voz en inglés no está disponible en este dispositivo."
            )
        }
        self.recognizer = recognizer
        pendingText = ""
        beginRecognition()
        scheduleRenewal()
    }

    func stop() async {
        renewalTask?.cancel()
        renewalTask = nil
        segmentTask?.cancel()
        segmentTask = nil
        endRecognition()
    }

    nonisolated func submit(_ buffer: AVAudioPCMBuffer) {
        request?.append(buffer)
    }

    deinit {
        continuation.finish()
    }

    nonisolated private func requestAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func beginRecognition() {
        let newRequest = SFSpeechAudioBufferRecognitionRequest()
        newRequest.shouldReportPartialResults = true
        newRequest.requiresOnDeviceRecognition = true
        // Con puntuación, el fin de frase se detecta antes (ver `pauseBeforeCommit(for:)`) y la
        // traducción recibe frases con su punto o interrogación, que traduce mejor.
        newRequest.addsPunctuation = true
        // Glosario personal (paso 4 de MEJORAS.md): se relee en cada frase, así que lo que el
        // usuario añada a mitad de sesión se aplica desde la frase siguiente.
        newRequest.contextualStrings = GlossaryStore.savedTerms()
        request = newRequest

        recognitionTask = recognizer?.recognitionTask(with: newRequest) { [weak self] result, error in
            // Solo se extraen valores Sendable (String/Bool) del resultado antes de saltar al
            // main actor — `SFSpeechRecognitionResult`/`Error` no están auditados como Sendable.
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let errorDescription = error?.localizedDescription
            Task { @MainActor in
                self?.handle(text: text, isFinal: isFinal, errorDescription: errorDescription)
            }
        }
    }

    private func handle(text: String?, isFinal: Bool, errorDescription: String?) {
        if let text {
            continuation.yield(isFinal ? .finalTranscript(text) : .partialTranscript(text))
            if pendingText.isEmpty, !text.isEmpty {
                segmentStart = .now
            }
            pendingText = text
            lastUpdateTime = .now
            if isFinal {
                commitSegment()
            } else {
                scheduleSegmentCommit(after: PhrasePause.before(committing: text))
            }
        }
        // "No speech detected" llega casi siempre justo al llamar a `endAudio()` en
        // `endRecognition()` (se cierra la sesión de la frase anterior al confirmar la
        // siguiente) — es ruido esperado del propio ciclo de reinicio, no un fallo real.
        if let errorDescription, !errorDescription.localizedCaseInsensitiveContains("no speech detected") {
            continuation.yield(.failure(.recognitionFailed(errorDescription)))
        }
    }

    /// El reconocimiento en streaming reenvía la frase completa acumulada en cada actualización
    /// parcial (no solo la palabra nueva), así que traducir en cada actualización releía la
    /// frase entera desde el principio cada vez. En su lugar, se espera a una pausa breve sin
    /// nuevas palabras y se trata lo acumulado hasta ahí como una frase cerrada: se traduce, se
    /// sintetiza, y se reinicia el reconocimiento para que la siguiente frase empiece de cero.
    ///
    /// Cortar también por longitud (sin esperar pausa) se probó y se descartó: el framework de
    /// Translation traduce cada trozo sin el contexto del resto de la frase, y el resultado sale
    /// notablemente peor (casi palabra por palabra). Mejor algo más de espera que una traducción mala.
    ///
    /// Si la frase ya termina en `?`/`!` o en `.`, la espera se acorta (`PhrasePause`) en vez de
    /// los 700 ms fijos: es la parte más grande del retraso percibido (paso 3 de MEJORAS.md).
    private func scheduleSegmentCommit(after pause: Duration) {
        segmentTask?.cancel()
        segmentTask = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            self?.commitSegment()
        }
    }

    private func commitSegment() {
        segmentTask?.cancel()
        segmentTask = nil
        let text = pendingText.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingText = ""
        let now = ContinuousClock.now
        // Última palabra reconocida = cuando la persona terminó de hablar. Es el punto de partida
        // del retraso percibido, que se cierra cuando la traducción empieza a sonar.
        let phraseEndedAt = lastUpdateTime
        if let segmentStart {
            // "Capture": cuánto duró la frase hablada. "speechRecognition": la pausa de
            // silencio que se esperó antes de decidir que la frase había terminado (el
            // reconocimiento en sí ya iba en tiempo real, sin esa espera no habría nada que medir).
            continuation.yield(.stageLatency(.capture, segmentStart.duration(to: lastUpdateTime)))
            continuation.yield(.stageLatency(.speechRecognition, lastUpdateTime.duration(to: now)))
        }
        segmentStart = nil
        guard !text.isEmpty else {
            endRecognition()
            beginRecognition()
            return
        }
        output.translateAndSpeak(text, phraseEndedAt: phraseEndedAt)
        endRecognition()
        beginRecognition()
    }

    private func endRecognition() {
        request?.endAudio()
        recognitionTask?.cancel()
        request = nil
        recognitionTask = nil
    }

    private func scheduleRenewal() {
        renewalTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(50))
                guard !Task.isCancelled, let self else { return }
                self.commitSegment()
            }
        }
    }
}
