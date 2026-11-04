import AVFoundation
import CoreMedia
import NaturalLanguage
import os
import Speech

/// Igual que `OnDeviceEngine` (todo en el iPhone, sin coste), pero reconoce con `SpeechAnalyzer`
/// + `SpeechTranscriber` (iOS 26), la API que usa el Traducir de Apple, en vez de
/// `SFSpeechRecognizer`. La traducción y la voz son las mismas.
///
/// Por qué (2º intento del paso 6, 23/10/2026; ver docs/MEJORAS.md):
/// - **Un único reconocimiento continuo** durante toda la sesión, sin el límite de ~1 minuto ni
///   reinicios por frase (que se comían el principio de la frase siguiente).
/// - El propio reconocedor separa lo **provisional** (puede cambiar) de lo **definitivo**: solo se
///   traduce lo definitivo. Con `SFSpeechRecognizer` había que adivinar qué parte del texto era
///   nueva, y el reconocimiento continuo con él falló (frases repetidas o sordo, 23/10/2026).
/// - La puerta de voz ya no reinicia nada: en los silencios simplemente no se le pasa audio.
/// - **Detectar idioma** (23/10/2026): admite varios reconocedores sobre el mismo audio. Con
///   inglés y español a la vez, en cada frase gana el que está más seguro de lo que ha oído
///   (confianza media de sus palabras), y se traduce en ese sentido. Con `SFSpeechRecognizer` era
///   imposible: solo permite un reconocimiento activo a la vez.
///
/// Lo aprendido del 1er intento (21/10/2026: lento y la app se bloqueaba):
/// - Todo lo pesado (crear el transcriptor, descargar/cargar el modelo, `prepareToAnalyze`) va
///   fuera del hilo principal (`makeAnalyzer`), con tiempos en la consola.
/// - `.fastResults`: por defecto el transcriptor prioriza precisión sobre rapidez.
/// - Al parar, `cancelAndFinishNow()` (no esperar a que termine de analizar, que podía no volver).
/// - Si el reconocedor tarda en dar algo por definitivo, se le obliga (`finalize`) tras la misma
///   pausa que el otro motor (250/400/700 ms según la puntuación).
@available(iOS 26.0, *)
@MainActor
final class SpeechAnalyzerEngine: TranslationEngine {
    let events: AsyncStream<TranslationEngineEvent>
    /// `nonisolated`: `yield` es seguro desde cualquier hilo (lo usan `synthesize` y
    /// `makeAnalyzer`, fuera del main actor).
    private nonisolated let continuation: AsyncStream<TranslationEngineEvent>.Continuation

    /// Sentidos que se reconocen a la vez: uno normalmente; inglés y español con "Detectar idioma".
    nonisolated let directions: [TranslationDirection]
    /// El principal (el único sin "Detectar idioma"); también desempata.
    nonisolated var direction: TranslationDirection { directions[0] }
    nonisolated let speaksTranslation: Bool
    private nonisolated let voices: [TranslationDirection: AVSpeechSynthesisVoice]
    /// Ver el mismo campo en `OnDeviceEngine`.
    private nonisolated(unsafe) let synthesizer = AVSpeechSynthesizer()

    private var analyzer: SpeechAnalyzer?
    private var resultsTasks: [Task<Void, Never>] = []
    private var segmentTask: Task<Void, Never>?

    /// Escritos en `start()` (main actor) antes de empezar a pasar audio (`FeedState.isReady`), y leídos
    /// en `submit(_:)` desde el hilo de audio. `yield` es seguro desde cualquier hilo; el
    /// compilador no puede verificar el resto, de ahí `nonisolated(unsafe)` (igual que en el 1er
    /// intento, que compilaba).
    private nonisolated(unsafe) var inputBuilder: AsyncStream<AnalyzerInput>.Continuation?
    private nonisolated(unsafe) var analyzerFormat: AVAudioFormat?
    /// Solo se toca desde el hilo de audio (`submit(_:)`).
    private nonisolated(unsafe) var converter: AVAudioConverter?
    /// Lo que comparten `submit(_:)` (hilo de audio) y el main actor, con lock.
    nonisolated private struct FeedState: @unchecked Sendable {
        /// Si se le pasa el audio al analizador. `false` mientras está suspendido (silencio largo
        /// o "Responder") o terminando.
        var isFeeding = true
        /// El analizador ya ha arrancado.
        var isReady = false
        /// Audio que llega mientras arranca (cargar el modelo tarda más que con
        /// `SFSpeechRecognizer`): se le pasa en cuanto esté listo, para no perder lo primero que se
        /// diga (p. ej. al pulsar "Responder" y hablar enseguida). Copias, como mucho 5 s.
        var early: [AVAudioPCMBuffer] = []
    }
    private nonisolated let feed = OSAllocatedUnfairLock(initialState: FeedState())

    /// Lo que lleva oído cada reconocedor (uno por sentido) en la frase en curso.
    private struct Lane {
        let direction: TranslationDirection
        /// Texto definitivo de la frase en curso, aún sin mandar a traducir.
        var finalizedText = ""
        /// Lo que el reconocedor está oyendo ahora mismo y todavía puede cambiar.
        var volatileText = ""
        /// Confianza del reconocedor (suma ponderada por letras, y su peso), de lo definitivo y
        /// de lo provisional. Solo con varios sentidos.
        var finalConfidence = Confidence()
        var volatileConfidence = Confidence()
        /// Hasta dónde llega en el audio lo definitivo / lo provisional de esta frase.
        var finalEnd: CMTime?
        var volatileEnd: CMTime?

        var live: String {
            [finalizedText, volatileText].filter { !$0.isEmpty }.joined(separator: " ")
        }

        /// Media de 0 a 1, o `nil` si el reconocedor no la ha dado.
        var confidence: Double? {
            let weight = finalConfidence.weight + volatileConfidence.weight
            return weight > 0 ? (finalConfidence.sum + volatileConfidence.sum) / weight : nil
        }
    }

    /// Un trozo de un resultado (una palabra o un signo), con su momento en el audio y la
    /// confianza del reconocedor si la hay.
    nonisolated struct Piece: Sendable {
        let text: String
        let audioRange: CMTimeRange?
        let confidence: Double?
    }

    nonisolated struct Confidence: Sendable {
        var sum = 0.0
        var weight = 0.0
    }

    private var lanes: [Lane]
    /// El último `liveLanguage` mandado (solo se avisa al cambiar).
    private var reportedLiveDirection: TranslationDirection?
    private var anyVolatile: Bool { lanes.contains { !$0.volatileText.isEmpty } }
    private var segmentStart: ContinuousClock.Instant?
    /// Última vez que llegó texto: la mejor aproximación a "cuándo terminó de hablar la persona"
    /// (igual que `lastUpdateTime` en `OnDeviceEngine`).
    private var lastSpeechAt: ContinuousClock.Instant = .now
    /// Se le ha pedido al analizador que dé por definitivo lo que tenga (`forceFinal`): en cuanto
    /// llegue, la frase se cierra sin esperar otra pausa.
    private var commitWhenFinal = false
    /// Hasta dónde del audio llega lo último reconocido (provisional o definitivo).
    private var lastResultEnd: CMTime?
    /// Hasta dónde del audio llegan las frases ya cerradas. Lo que un reconocedor entregue
    /// después sobre ese audio se descarta. Bug real (23/10/2026, "Detectar idioma"): al cerrar
    /// una frase con el ganador, el otro reconocedor seguía con su versión de ese mismo audio y la
    /// soltaba como frase nueva ("It's working well" → "It's working" + "Well?").
    private var committedThrough: CMTime?
    /// Ya se esperó, en esta frase, a que hablaran los reconocedores que no habían dicho nada.
    private var waitedForSilentLanes = false
    private var isFinishing = false
    private var isSuspended = false
    /// Del glosario, leído al arrancar: para corregir cada frase al cerrarla.
    private var glossaryTerms: [String] = []
    /// Si el micro sigue oyendo voz ahora mismo (lo pone `SessionViewModel` con la puerta de voz).
    /// Antes de cerrar una frase tras la pausa se mira: si la persona sigue hablando, el
    /// reconocedor va por detrás y se espera un poco más, como mucho `maxCommitDelay`. Bug real
    /// (01/11/2026, sin auriculares): "no me está pillando muy bien las últimas… frases" → el
    /// reconocedor ya había puesto punto tras "últimas", la frase se cerraba a las décimas y
    /// "frases" quedaba fuera.
    var isSpeechOngoing: (() -> Bool)?
    private static let maxCommitDelay: Duration = .milliseconds(1500)

    convenience init(direction: TranslationDirection = .otherToMine, speaksTranslation: Bool = true) {
        self.init(directions: [direction], speaksTranslation: speaksTranslation)
    }

    /// Varios sentidos = detectar el idioma; el primero es el principal (desempata).
    init(directions: [TranslationDirection], speaksTranslation: Bool = true) {
        precondition(!directions.isEmpty)
        self.directions = directions
        self.speaksTranslation = speaksTranslation
        var voices: [TranslationDirection: AVSpeechSynthesisVoice] = [:]
        for direction in directions {
            voices[direction] = OnDeviceEngine.cachedVoice(for: direction)
        }
        self.voices = voices
        lanes = directions.map { Lane(direction: $0) }
        (events, continuation) = AsyncStream.makeStream()
    }

    deinit {
        continuation.finish()
    }

    func start() async throws {
        let startedAt = ContinuousClock.now
        let withConfidence = directions.count > 1
        glossaryTerms = GlossaryStore.savedTerms()
        let (analyzer, transcribers, format) = try await Self.makeAnalyzer(
            locales: directions.map(\.recognitionLocale),
            withConfidence: withConfidence,
            glossary: glossaryTerms,
            continuation: continuation
        )
        self.analyzer = analyzer
        analyzerFormat = format
        if speaksTranslation {
            Task.detached(priority: .utility) { [weak self] in
                self?.warmUpSynthesizer()
            }
        }

        // Los resultados no son acumulativos como en `SFSpeechRecognizer`: llega un trozo
        // definitivo, y luego resultados provisionales del siguiente que se van sustituyendo
        // hasta que también se vuelve definitivo.
        for (lane, transcriber) in transcribers.enumerated() {
            let label = directions[lane].recognitionLocale.identifier
            resultsTasks.append(Task { [weak self] in
                do {
                    for try await result in transcriber.results {
                        // Cada trozo del texto con su momento en el audio y su confianza.
                        let pieces = result.text.runs.map { run in
                            Piece(
                                text: String(result.text[run.range].characters),
                                audioRange: run.audioTimeRange,
                                confidence: withConfidence ? run.transcriptionConfidence.map { Double($0) } : nil
                            )
                        }
                        // Diagnóstico (23/10/2026): qué entrega el analizador exactamente.
                        print("[Traductor] SpeechAnalyzer \(label): \(result.isFinal ? "DEFINITIVO" : "provisional") [\(String(format: "%.2f", result.range.start.seconds))s +\(String(format: "%.2f", result.range.duration.seconds))s] \"\(String(result.text.characters))\"")
                        self?.handle(lane: lane, pieces: pieces, isFinal: result.isFinal, range: result.range)
                    }
                } catch {
                    self?.continuation.yield(.failure(.recognitionFailed(error.localizedDescription)))
                }
            })
        }

        let (inputSequence, builder) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: inputSequence)
        // Último: a partir de aquí `submit(_:)` empieza a pasar audio.
        inputBuilder = builder
        feed.withLockUnchecked { $0.isReady = true }
        print("[Traductor] SpeechAnalyzer (\(directions.map(\.rawValue).joined(separator: " + "))): listo en \(startedAt.duration(to: .now))")
    }

    /// Fuera del hilo principal (`@concurrent`): crear el transcriptor, descargar el modelo la
    /// primera vez y cargarlo (`prepareToAnalyze`) es lo lento, y en el 1er intento bloqueaba la
    /// app. Cada paso deja su tiempo en la consola, para saber cuál tarda si vuelve a pasar.
    @concurrent
    nonisolated private static func makeAnalyzer(
        locales: [Locale],
        withConfidence: Bool,
        glossary: [String],
        continuation: AsyncStream<TranslationEngineEvent>.Continuation
    ) async throws -> sending (SpeechAnalyzer, [SpeechTranscriber], AVAudioFormat?) {
        var stepStart = ContinuousClock.now
        func logStep(_ name: String) {
            print("[Traductor] SpeechAnalyzer: \(name) en \(stepStart.duration(to: .now))")
            stepStart = .now
        }
        var transcribers: [SpeechTranscriber] = []
        var supportedLocales: [Locale] = []
        for locale in locales {
            guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
                throw TranslationEngineError.recognitionFailed(
                    String(localized: "El reconocimiento de voz en \(locale.identifier) no está disponible en este dispositivo.")
                )
            }
            supportedLocales.append(supported)
            transcribers.append(SpeechTranscriber(
                locale: supported,
                transcriptionOptions: [],
                reportingOptions: [.volatileResults, .fastResults],
                // Momento de cada palabra en el audio (para no repetir lo de una frase ya
                // cerrada) y, con "Detectar idioma", su confianza (decide el idioma).
                attributeOptions: withConfidence ? [.audioTimeRange, .transcriptionConfidence] : [.audioTimeRange]
            ))
        }
        logStep("transcriptores creados (\(transcribers.count))")
        // El modelo de cada idioma se descarga una vez; las siguientes sesiones ya lo tienen. Con
        // el tope de 5 idiomas por app, primero se hace sitio (ver `ConversationLanguage`).
        await ConversationLanguage.makeRoomForSpeechModels(keeping: supportedLocales + [ConversationLanguage.mine.locale])
        if let installation = try await AssetInventory.assetInstallationRequest(supporting: transcribers) {
            continuation.yield(.failure(.recognitionFailed(String(localized: "Descargando el modelo de voz (solo la primera vez)…"))))
            try await installation.downloadAndInstall()
            logStep("modelo descargado")
        }
        let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: transcribers)
        let analyzer = SpeechAnalyzer(modules: transcribers)
        // Glosario personal (paso 4), como contexto del analizador para toda la sesión. ANTES de
        // `prepareToAnalyze`, que es cuando se prepara el vocabulario: después daba "Failed to
        // update EAR context on worker: Invalid JIT profile" (una vez por idioma) y el glosario no
        // se aplicaba (26/10/2026). Sin `try?`: si falla, que se vea en la consola. Si aun así no
        // se aplica, `GlossaryStore.corrected` corrige al cerrar cada frase.
        let terms = glossary.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if !terms.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = terms
            do {
                try await analyzer.setContext(context)
                logStep("glosario aplicado (\(terms.count) términos)")
            } catch {
                print("[Traductor] SpeechAnalyzer: el glosario no se pudo aplicar: \(error)")
            }
        }
        try await analyzer.prepareToAnalyze(in: format)
        logStep("modelo cargado")
        return (analyzer, transcribers, format)
    }

    nonisolated private func warmUpSynthesizer() {
        for direction in directions where direction.targetLanguage.hasVoice {
            let utterance = AVSpeechUtterance(string: direction.synthesisWarmUpText)
            utterance.voice = voices[direction]
            synthesizer.write(utterance) { _ in }
        }
    }

    func stop() async {
        isFinishing = true
        setFeeding(false)
        segmentTask?.cancel()
        segmentTask = nil
        inputBuilder?.finish()
        inputBuilder = nil
        await analyzer?.cancelAndFinishNow()
        resultsTasks.forEach { $0.cancel() }
        resultsTasks = []
        analyzer = nil
    }

    /// Al soltar "Responder": no hay más audio, todo lo oído se da por definitivo y se traduce ya.
    /// El temporizador es un respaldo por si el resultado definitivo no llega.
    func finishSpeaking() {
        isFinishing = true
        setFeeding(false)
        inputBuilder?.finish()
        inputBuilder = nil
        commitWhenFinal = true
        let analyzer = analyzer
        Task {
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        }
        scheduleBackupCommit()
    }

    /// Silencio largo (puerta de voz) o "Responder": se deja de pasar audio, sin cerrar nada. Lo
    /// que estuviera a medias se da por definitivo y se traduce.
    func suspendListening() {
        guard !isFinishing, !isSuspended else { return }
        print("[Traductor] SpeechAnalyzer (\(direction.rawValue)): se suspende")
        isSuspended = true
        setFeeding(false)
        guard lanes.contains(where: { !$0.live.isEmpty }) else { return }
        forceFinal()
        scheduleBackupCommit()
    }

    /// Vuelve a pasarle audio. Sin reinicio: el analizador sigue donde estaba (la puerta de voz le
    /// pasa antes su pre-escucha).
    func resumeListening() {
        isSuspended = false
        guard !isFinishing else { return }
        print("[Traductor] SpeechAnalyzer (\(direction.rawValue)): se reanuda")
        setFeeding(true)
    }

    private func setFeeding(_ feeding: Bool) {
        feed.withLockUnchecked { state in
            state.isFeeding = feeding
            state.early.removeAll()
        }
    }

    nonisolated func submit(_ buffer: AVAudioPCMBuffer) {
        let toSend: [AVAudioPCMBuffer]? = feed.withLockUnchecked { state in
            guard state.isFeeding else { return nil }
            guard state.isReady else {
                if let copy = VoiceActivityGate.copy(buffer) {
                    state.early.append(copy)
                    var total = state.early.reduce(0.0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
                    while total > 5, let first = state.early.first {
                        total -= Double(first.frameLength) / first.format.sampleRate
                        state.early.removeFirst()
                    }
                }
                return nil
            }
            defer { state.early.removeAll() }
            return state.early + [buffer]
        }
        // La conversión, aquí (hilo de audio) y no dentro del lock: `converter` solo se toca
        // desde este hilo.
        guard let toSend, let inputBuilder, let analyzerFormat else { return }
        for item in toSend {
            if let converted = convert(item, to: analyzerFormat) {
                inputBuilder.yield(AnalyzerInput(buffer: converted))
            }
        }
    }

    /// Siempre devuelve un búfer NUEVO: el del micro se reutiliza en cuanto vuelve el callback, y
    /// el analizador lo lee más tarde. Además el analizador suele pedir otro formato (16 kHz mono)
    /// que el del micrófono (44,1/48 kHz).
    ///
    /// El conversor se mantiene entre búferes (`.noDataNow`, no `.endOfStream`): es un flujo
    /// continuo, y así no se pierden ni se repiten muestras entre un búfer y el siguiente.
    nonisolated private func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let converter else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        // `convert` llama al bloque de forma síncrona dentro de esta misma función; estas
        // variables solo viven aquí, de ahí `nonisolated(unsafe)`.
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

    private func handle(lane index: Int, pieces: [Piece], isFinal: Bool, range: CMTimeRange) {
        // Fuera lo que cae en una frase ya cerrada (por el centro de cada trozo; los que no
        // traen momento se quedan).
        var kept = pieces
        if let committedThrough {
            kept = pieces.filter { piece in
                guard let audioRange = piece.audioRange else { return true }
                return audioRange.start + CMTimeMultiplyByFloat64(audioRange.duration, multiplier: 0.5) > committedThrough
            }
            if kept.count < pieces.count {
                print("[Traductor] SpeechAnalyzer: se descartan \(pieces.count - kept.count) trozos de una frase ya cerrada")
            }
        }
        let text = kept.map(\.text).joined()
        var confidence = Confidence()
        for piece in kept {
            guard let value = piece.confidence else { continue }
            let letters = Double(piece.text.count)
            confidence.sum += value * letters
            confidence.weight += letters
        }
        let endsAt = range.end
        if Self.hasWords(text) {
            lastResultEnd = endsAt
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Bug real (23/10/2026): tras la 1ª frase, al decir "Hello" se traducía y se decía ".". El
        // analizador entrega a veces la puntuación como un trozo aparte: sin letras ni números no
        // es una frase. Si hay frase en curso se le pega (es su punto final); si no, se descarta.
        let hasWords = Self.hasWords(trimmed)
        if hasWords {
            if segmentStart == nil { segmentStart = .now }
            lastSpeechAt = .now
        }
        if isFinal {
            if hasWords {
                lanes[index].finalizedText = lanes[index].finalizedText.isEmpty ? trimmed : lanes[index].finalizedText + " " + trimmed
                lanes[index].finalConfidence.sum += confidence.sum
                lanes[index].finalConfidence.weight += confidence.weight
                lanes[index].finalEnd = endsAt
            } else {
                // Definitivo SIN palabras (solo signos, ",...") con texto provisional pendiente: el
                // reconocedor lo había oído bien y al darlo por definitivo lo perdió. Bug real
                // (26/10/2026, "Detectar idioma", tras sonar una traducción): el inglés escribía
                // "Very well, thanks for asking.", el definitivo llegaba como ",...", el inglés se
                // quedaba vacío y ganaba el español ("Me da igual, Thanks for Asking"). Se
                // conserva lo provisional como definitivo.
                if !lanes[index].volatileText.isEmpty {
                    print("[Traductor] SpeechAnalyzer \(lanes[index].direction.recognitionLocale.identifier): definitivo sin palabras, se conserva \"\(lanes[index].volatileText)\"")
                    let kept = lanes[index].volatileText
                    lanes[index].finalizedText = lanes[index].finalizedText.isEmpty ? kept : lanes[index].finalizedText + " " + kept
                    lanes[index].finalConfidence.sum += lanes[index].volatileConfidence.sum
                    lanes[index].finalConfidence.weight += lanes[index].volatileConfidence.weight
                    lanes[index].finalEnd = lanes[index].volatileEnd ?? lanes[index].finalEnd
                }
                if !lanes[index].finalizedText.isEmpty, !Self.endsWithPunctuation(lanes[index].finalizedText) {
                    lanes[index].finalizedText += trimmed
                }
            }
            lanes[index].volatileText = ""
            lanes[index].volatileConfidence = Confidence()
        } else {
            lanes[index].volatileText = hasWords ? trimmed : ""
            lanes[index].volatileConfidence = hasWords ? confidence : Confidence()
            lanes[index].volatileEnd = hasWords ? endsAt : nil
        }
        let best = bestLane()
        let live = lanes[best].live
        if lanes.count > 1, hasWords, reportedLiveDirection != lanes[best].direction {
            reportedLiveDirection = lanes[best].direction
            continuation.yield(.liveLanguage(lanes[best].direction))
        }
        continuation.yield(.partialTranscript(live))

        if commitWhenFinal, !anyVolatile {
            commitSegment()
            return
        }
        // Tras la pausa (más corta si termina en punto o interrogación): si todo es definitivo se
        // cierra la frase; si queda algo provisional, se le pide al analizador que lo dé por
        // definitivo, y la frase se cierra en cuanto llegue.
        guard !live.isEmpty else { return }
        let pause = OnDeviceEngine.pauseBeforeCommit(for: live)
        segmentTask?.cancel()
        segmentTask = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let self else { return }
            // Sigue hablando: dar tiempo al reconocedor (cada resultado nuevo cancela esta tarea y
            // vuelve a empezar la pausa, así que esto solo cubre lo que aún no ha escrito).
            var extra: Duration = .zero
            while self.isSpeechOngoing?() == true, extra < Self.maxCommitDelay {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                extra += .milliseconds(150)
            }
            if extra > .zero {
                print("[Traductor] SpeechAnalyzer: aún se oye voz, la frase se cierra \(extra) más tarde")
            }
            if !self.anyVolatile {
                self.commitSegment()
            } else {
                self.forceFinal(throughLastResult: true)
                self.scheduleBackupCommit()
            }
        }
    }

    /// El reconocedor que gana en la frase en curso, entre los que han oído palabras. Empate o
    /// sin datos → el principal.
    ///
    /// Puntuación = idioma del texto (60 %) + confianza del reconocedor (40 %). Solo con la
    /// confianza se equivocaba (23/10/2026): el reconocedor de español, al oír inglés, escribía
    /// palabras en inglés muy seguro ("Thanks For Us", "It's working") y ganaba. Pero ese texto
    /// está en inglés, y el detector de idioma del iPhone (`NaturalLanguage`, sin red) lo delata.
    private func bestLane() -> Int {
        guard lanes.count > 1 else { return 0 }
        var best = 0
        var bestScore = -1.0
        for index in lanes.indices where Self.hasWords(lanes[index].live) {
            let score = score(of: lanes[index])
            if score > bestScore {
                best = index
                bestScore = score
            }
        }
        return best
    }

    private func score(of lane: Lane) -> Double {
        let language = Self.languageProbability(lane.live, is: lane.direction, among: directions)
        switch (language, lane.confidence) {
        case let (language?, confidence?): return 0.6 * language + 0.4 * confidence
        case let (language?, nil): return language
        case let (nil, confidence?): return confidence
        case (nil, nil): return 0
        }
    }

    /// El sentido cuyo idioma es, con más de un 80 % de seguridad, el del texto escrito. `nil` si
    /// no está claro (frases muy cortas, palabras que existen en los dos idiomas…).
    static func writtenLanguage(of text: String, among directions: [TranslationDirection]) -> TranslationDirection? {
        guard wordCount(text) >= 2 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = directions.map(\.spokenLanguage)
        recognizer.processString(text)
        guard let top = recognizer.languageHypotheses(withMaximum: 1).max(by: { $0.value < $1.value }),
              top.value > 0.8 else { return nil }
        return directions.first { $0.spokenLanguage == top.key }
    }

    /// Palabras de verdad, no separadas por espacios: el chino o el japonés no los usan.
    static func wordCount(_ text: String) -> Int {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).count
    }

    /// Probabilidad (0-1) de que `text` esté en el idioma que reconoce `direction`, eligiendo solo
    /// entre los idiomas de la conversación. Sirve para cualquier idioma (no solo inglés/español).
    private static func languageProbability(
        _ text: String,
        is direction: TranslationDirection,
        among directions: [TranslationDirection]
    ) -> Double? {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = directions.map(\.spokenLanguage)
        recognizer.processString(text)
        return recognizer.languageHypotheses(withMaximum: directions.count)[direction.spokenLanguage]
    }

    private static func endsWithPunctuation(_ text: String) -> Bool {
        text.last.map { $0.isPunctuation } ?? false
    }

    private static func hasWords(_ text: String) -> Bool {
        text.contains { $0.isLetter || $0.isNumber }
    }

    /// Pide al analizador que dé por definitivo lo oído hasta ahora.
    ///
    /// `throughLastResult`: solo hasta el final de lo último reconocido, no hasta el final del
    /// audio. Bug real (23/10/2026): tras una pausa, si la persona ya había empezado a decir lo
    /// siguiente ("okay", o el resto de la frase), esas décimas aún no tenían texto, y al cerrar
    /// todo el audio la palabra quedaba cortada y se perdía. Así lo nuevo sigue abierto y va a la
    /// frase siguiente. Al suspender o terminar, todo (`nil`): ya no llega más audio.
    private func forceFinal(throughLastResult: Bool = false) {
        commitWhenFinal = true
        let analyzer = analyzer
        let end = throughLastResult ? lastResultEnd : nil
        Task {
            try? await analyzer?.finalize(through: end)
        }
    }

    /// Por si el resultado definitivo pedido no llega: se cierra con lo que haya.
    private func scheduleBackupCommit() {
        segmentTask?.cancel()
        segmentTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled, let self else { return }
            for index in self.lanes.indices where !self.lanes[index].volatileText.isEmpty {
                self.lanes[index].finalizedText = self.lanes[index].live
                self.lanes[index].finalEnd = self.lanes[index].volatileEnd ?? self.lanes[index].finalEnd
                self.lanes[index].volatileText = ""
                self.lanes[index].finalConfidence.sum += self.lanes[index].volatileConfidence.sum
                self.lanes[index].finalConfidence.weight += self.lanes[index].volatileConfidence.weight
                self.lanes[index].volatileConfidence = Confidence()
            }
            self.commitSegment()
        }
    }

    private func commitSegment() {
        segmentTask?.cancel()
        segmentTask = nil
        // "Detectar idioma": si algún reconocedor aún no ha dicho nada (va más lento), se le
        // espera una vez, 0,6 s; si no, el otro ganaba sin competir (23/10/2026: "Thanks for
        // ask" → "Thanks For Us" en español). Si en ese rato llega algo, se vuelve a decidir.
        if lanes.count > 1, !waitedForSilentLanes,
           lanes.contains(where: { Self.hasWords($0.live) }),
           lanes.contains(where: { !Self.hasWords($0.live) }) {
            waitedForSilentLanes = true
            segmentTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
                self?.commitSegment()
            }
            return
        }
        waitedForSilentLanes = false
        commitWhenFinal = false
        let best = bestLane()
        if lanes.count > 1 {
            let candidates = lanes.map { lane in
                let language = Self.languageProbability(lane.live, is: lane.direction, among: directions)
                let numbers = "idioma \(language.map { String(format: "%.2f", $0) } ?? "-") conf \(lane.confidence.map { String(format: "%.2f", $0) } ?? "-") = \(String(format: "%.2f", score(of: lane)))"
                return "\(lane.direction.recognitionLocale.identifier) \(numbers) \"\(lane.finalizedText)\""
            }
            print("[Traductor] Detectar idioma: \(candidates.joined(separator: " | ")) → \(lanes[best].direction.rawValue)")
        }
        var direction = lanes[best].direction
        // Si el texto ganador está claramente en OTRO idioma de la conversación, se traduce como
        // ese idioma: el reconocedor de español a veces escribe en inglés lo que oye en inglés
        // ("Thanks For Us"), y ese texto se traduce bien como inglés.
        if lanes.count > 1, let written = Self.writtenLanguage(of: lanes[best].finalizedText, among: directions),
           written != direction {
            print("[Traductor] Detectar idioma: el texto está en \(written.spokenLanguage.rawValue) → se traduce como \(written.rawValue)")
            direction = written
        }
        if let end = lanes[best].finalEnd {
            committedThrough = max(committedThrough ?? end, end)
        }
        // Sin signos sueltos al principio (". Hello" → "Hello").
        // El glosario, también aquí ("Rahul" → "Raul"): el contexto del analizador no siempre
        // basta (o no se llega a aplicar).
        let text = GlossaryStore.corrected(
            String(lanes[best].finalizedText.drop { $0.isPunctuation || $0.isWhitespace }),
            terms: glossaryTerms
        )
        lanes = directions.map { Lane(direction: $0) }
        guard Self.hasWords(text) else { return }
        let now = ContinuousClock.now
        let phraseEndedAt = lastSpeechAt
        if let segmentStart {
            // Mismo significado que en `OnDeviceEngine`. "speechRecognition" también le dice a
            // "Responder" que hay una frase más mandada a traducir.
            continuation.yield(.stageLatency(.capture, segmentStart.duration(to: phraseEndedAt)))
            continuation.yield(.stageLatency(.speechRecognition, phraseEndedAt.duration(to: now)))
        }
        segmentStart = nil
        continuation.yield(.finalTranscript(text))
        // En orden, sin cancelar la anterior (ver `OnDeviceEngine.commitSegment`).
        Task {
            do {
                let translateStart = ContinuousClock.now
                let translated = try await TranslationBridge.bridge(for: direction).translate(text)
                continuation.yield(.stageLatency(.translation, translateStart.duration(to: .now)))
                continuation.yield(.translatedText(source: text, target: translated, direction: direction))
                if speaksTranslation {
                    synthesize(translated, direction: direction, phraseEndedAt: phraseEndedAt)
                }
            } catch {
                continuation.yield(.failure(.translationFailed(error.localizedDescription)))
            }
        }
    }

    /// Igual que en `OnDeviceEngine`: el cierre lo invoca el sintetizador desde su propio hilo.
    nonisolated private func synthesize(_ text: String, direction: TranslationDirection, phraseEndedAt: ContinuousClock.Instant) {
        // Sin voz en ese idioma (tagalo), solo texto: la voz por defecto lo leería con otro acento.
        guard !text.isEmpty, direction.targetLanguage.hasVoice else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voices[direction]
        let continuation = continuation
        let synthesisStart = ContinuousClock.now
        var reportedFirstBuffer = false
        synthesizer.write(utterance) { buffer in
            guard let pcmBuffer = buffer as? AVAudioPCMBuffer, pcmBuffer.frameLength > 0 else { return }
            let isFirstBuffer = !reportedFirstBuffer
            if isFirstBuffer {
                reportedFirstBuffer = true
                continuation.yield(.stageLatency(.speechSynthesis, synthesisStart.duration(to: .now)))
            }
            continuation.yield(.synthesizedAudio(pcmBuffer, phraseEndedAt: isFirstBuffer ? phraseEndedAt : nil, direction: direction))
        }
    }
}
