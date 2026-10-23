import AVFoundation
import Speech

/// Translation engine that runs entirely on the iPhone with Apple's Speech, Translation and
/// AVSpeechSynthesizer frameworks. No network calls, no cost, works offline once the on-device
/// speech model is downloaded.
@MainActor
final class OnDeviceEngine: TranslationEngine {
    let events: AsyncStream<TranslationEngineEvent>
    /// `nonisolated`: `AsyncStream.Continuation.yield(_:)` está documentado como seguro
    /// desde cualquier hilo — lo usan tanto `synthesize(_:)` (nonisolated, hilo de
    /// AVSpeechSynthesizer) como el resto de métodos (main actor).
    private nonisolated let continuation: AsyncStream<TranslationEngineEvent>.Continuation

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
    /// Tras `finishSpeaking()`: al cerrar la frase no se vuelve a abrir el reconocimiento.
    private var isFinishing = false
    /// Suspendido mientras otro motor reconoce ("Responder hablando"): el iPhone solo permite UN
    /// reconocimiento de voz activo a la vez en la app; si este se reabre, corta al otro (y el
    /// otro a este, en bucle — bug real 22/10/2026). `resumeListening()` lo quita.
    private var isSuspended = false
    /// Para frenar los reabrir automáticos si el reconocimiento se corta una y otra vez.
    private var lastAutoRestartAt: ContinuousClock.Instant?

    /// Cada reconocimiento lleva un número: los resultados que lleguen de uno ya cerrado se
    /// ignoran.
    private var phraseNumber = 0
    /// RECONOCIMIENTO CONTINUO (como el Traducir de Apple): ya no se cierra y se vuelve a abrir
    /// el reconocimiento en cada frase — en cada arranque se perdían décimas y con ellas el
    /// principio de la frase siguiente (bug 22/10/2026). El reconocedor devuelve todo lo dicho
    /// desde que empezó; esto cuenta cuántas palabras de eso ya se han mandado a traducir, y la
    /// frase en curso es lo que viene después.
    private var committedWordCount = 0
    /// Las palabras ya traducidas, normalizadas: para notar cuándo el reconocedor ha empezado de
    /// cero (ver `transcriptionWasReset(_:)`).
    private var committedWords: [String] = []
    /// Todo lo traducido en este reconocimiento, aunque el reconocedor haya empezado de cero
    /// entre medias: a veces, tras empezar de cero, vuelve a dar el texto completo (sobre todo en
    /// el resultado definitivo), y sin esto se tomaba por nuevo y se traducía otra vez.
    private var committedHistory: [String] = []
    /// Palabras del último resultado (para saber hasta dónde se ha traducido al cerrar una frase).
    private var latestWords: [WordConfidence] = []
    /// Por debajo de esto una palabra se marca como dudosa. Las confianzas del reconocedor van de
    /// 0 a 1; 0 significa "sin dato" (resultados parciales) y no cuenta como dudosa.
    private static let uncertaintyThreshold: Float = 0.5

    /// `write(_:toBufferCallback:)` invoca el callback desde un hilo interno de AVSpeechSynthesis,
    /// no el main actor — igual que `request`, necesita `nonisolated(unsafe)` para poder tocarlo
    /// desde el método `nonisolated` que registra ese callback.
    private nonisolated(unsafe) let synthesizer = AVSpeechSynthesizer()

    /// Leído desde `submit(_:)` en el hilo de audio en tiempo real, escrito desde el main actor
    /// en `beginRecognition()`/`endRecognition()`. `append(_:)` de
    /// `SFSpeechAudioBufferRecognitionRequest` está documentado como seguro desde cualquier hilo;
    /// `nonisolated(unsafe)` es necesario porque el compilador no puede verificar eso por sí solo.
    private nonisolated(unsafe) var request: SFSpeechAudioBufferRecognitionRequest?

    /// Pausa sin palabras nuevas tras la que se da la frase por cerrada (respaldo).
    private static let silencePause: Duration = .milliseconds(700)
    /// Pausa más corta cuando el reconocedor ya ha puesto interrogación o exclamación al final:
    /// la frase casi seguro ha terminado. No es cero porque el reconocedor a veces pone
    /// puntuación provisional y la quita al oír la palabra siguiente — si llega texto nuevo en
    /// este margen, se vuelve a esperar. Ver docs/MEJORAS.md §3.
    private static let questionPause: Duration = .milliseconds(250)
    /// Con punto hace falta más margen: el reconocedor pone un punto en cuanto hay una pausa
    /// para pensar a mitad de frase ("I have to go to the store… to buy some milk"), y con
    /// 250 ms se cortaba la frase en dos. Probado en dispositivo real (21/10/2026).
    private static let periodPause: Duration = .milliseconds(400)
    /// Abreviaturas que terminan en punto sin cerrar la frase ("Mr." Smith).
    private static let abbreviations: Set<String> = ["mr.", "mrs.", "ms.", "dr.", "st.", "jr.", "sr.", "vs."]

    /// Qué idioma se reconoce y a cuál se traduce. Todo lo que depende del idioma sale de aquí.
    nonisolated let direction: TranslationDirection
    /// Mejor voz instalada del idioma de destino. `nonisolated` por lo mismo que
    /// `synthesizer`: la usa `synthesize(_:phraseEndedAt:)`, que no está en el main actor.
    private nonisolated let voice: AVSpeechSynthesisVoice?

    /// `false` en el modo de dos iPhones: la traducción la dice en voz alta el OTRO iPhone, así
    /// que aquí no se sintetiza (ahorra CPU y batería).
    nonisolated let speaksTranslation: Bool

    init(direction: TranslationDirection = .englishToSpanish, speaksTranslation: Bool = true) {
        self.direction = direction
        self.speaksTranslation = speaksTranslation
        voice = Self.cachedVoice(for: direction)
        (events, continuation) = AsyncStream.makeStream()
    }

    func start() async throws {
        let authStatus = await requestAuthorization()
        guard authStatus == .authorized else {
            throw TranslationEngineError.recognitionFailed(
                "Permiso de reconocimiento de voz denegado. Actívalo en Ajustes → Privacidad."
            )
        }
        // Fuera del hilo principal: crear el reconocedor carga el modelo de idioma y puede
        // tardar; en el main actor congelaba la animación del botón Iniciar (bug 22/10/2026).
        let recognizer = await Self.makeRecognizer(locale: direction.recognitionLocale)
        guard let recognizer, recognizer.isAvailable else {
            let language = direction == .englishToSpanish ? "inglés" : "español"
            throw TranslationEngineError.recognitionFailed(
                "El reconocimiento de voz en \(language) no está disponible en este dispositivo."
            )
        }
        self.recognizer = recognizer
        pendingText = ""
        // También fuera del hilo principal: cargar la voz es lento. `warmUpSynthesizer` es
        // `nonisolated` y el sintetizador es seguro desde cualquier hilo.
        if speaksTranslation {
            Task.detached(priority: .utility) { [weak self] in
                self?.warmUpSynthesizer()
            }
        }
        beginRecognition()
        scheduleRenewal()
    }

    /// `@concurrent`: con la concurrencia "accesible" del proyecto, una función `nonisolated
    /// async` se ejecutaría en el actor de quien la llama (el main actor); así corre en segundo
    /// plano. `sending`: el reconocedor se crea aquí y pasa entero al motor.
    @concurrent
    nonisolated private static func makeRecognizer(locale: Locale) async -> sending SFSpeechRecognizer? {
        SFSpeechRecognizer(locale: locale)
    }

    /// La primera síntesis de cada sesión es la más lenta: el sistema tiene que cargar la voz
    /// Se sintetiza una palabra al iniciar y se tira el audio, para que la primera frase real no
    /// pague esa carga.
    /// `nonisolated` por la misma razón que `synthesize(_:phraseEndedAt:)`: el cierre lo invoca
    /// el sintetizador desde su propio hilo.
    nonisolated private func warmUpSynthesizer() {
        let utterance = AVSpeechUtterance(string: direction.synthesisWarmUpText)
        utterance.voice = voice
        synthesizer.write(utterance) { _ in }
    }

    /// Al soltar "Responder": se deja de pasar audio al reconocedor (`endAudio`), que entonces
    /// da su resultado definitivo — y eso ya cierra la frase (`handle` → `commitSegment`). El
    /// temporizador es un respaldo por si ese resultado no llega (p. ej. no se dijo nada).
    func finishSpeaking() {
        isFinishing = true
        renewalTask?.cancel()
        renewalTask = nil
        segmentTask?.cancel()
        request?.endAudio()
        segmentTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            self?.commitSegment(restart: true)
        }
    }

    func stop() async {
        // Un resultado tardío del reconocedor (ya cancelado) no debe volver a abrir el
        // reconocimiento: el motor quedaba funcionando en paralelo al nuevo tras pausar/reanudar.
        isFinishing = true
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
        phraseNumber += 1
        let phrase = phraseNumber

        committedWordCount = 0
        committedWords = []
        committedHistory = []
        latestWords = []

        recognitionTask = recognizer?.recognitionTask(with: newRequest) { [weak self] result, error in
            // Solo se extraen valores Sendable (String/Bool/Float) del resultado antes de saltar
            // al main actor — `SFSpeechRecognitionResult`/`Error` no están auditados como Sendable.
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let words = result?.bestTranscription.segments.map {
                WordConfidence(
                    word: $0.substring,
                    confidence: $0.confidence,
                    endOffset: $0.substringRange.location + $0.substringRange.length
                )
            } ?? []
            let errorDescription = error?.localizedDescription
            Task { @MainActor in
                self?.handle(phrase: phrase, text: text, isFinal: isFinal, words: words, errorDescription: errorDescription)
            }
        }
    }

    /// Una palabra reconocida y lo seguro que estaba el reconocedor de ella.
    nonisolated private struct WordConfidence: Sendable {
        let word: String
        let confidence: Float
        /// Dónde acaba la palabra en el texto completo (UTF-16, como `NSRange`).
        let endOffset: Int
    }

    /// Lo dicho después de las `count` primeras palabras (ya traducidas): la frase en curso. Sin
    /// los signos que quedaran al principio ("Hello. How are" → "How are").
    private static func pendingPart(of text: String, words: [WordConfidence], after count: Int) -> String {
        guard count > 0 else { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        // El reconocedor a veces rehace palabras ya dichas y devuelve menos: nada nuevo todavía.
        guard words.count > count else { return "" }
        let utf16 = text.utf16
        guard let index = utf16.index(utf16.startIndex, offsetBy: words[count - 1].endOffset, limitedBy: utf16.endIndex),
              let start = String.Index(index, within: text) else { return "" }
        let rest = text[start...].drop { $0.isWhitespace || $0.isPunctuation }
        return String(rest).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Bug real (23/10/2026, tras el reconocimiento continuo): tras una pausa, el reconocedor del
    /// iPhone a veces BORRA lo anterior y devuelve solo lo nuevo, sin avisar. Con menos palabras
    /// que las ya traducidas, `pendingPart` no veía nada nuevo y la app se quedaba sorda tras la
    /// primera frase. Se nota porque el principio ya no coincide con lo traducido: si menos de la
    /// mitad de las palabras coinciden en su sitio, es un texto nuevo. Si coinciden (el
    /// reconocedor solo ha rehecho alguna palabra), no.
    private func transcriptionWasReset(_ words: [WordConfidence]) -> Bool {
        guard committedWordCount > 0, !words.isEmpty else { return false }
        let overlap = min(words.count, committedWords.count)
        guard overlap > 0 else { return false }
        let matches = Self.matchCount(words, committedWords)
        return matches * 2 < overlap || (words.count < committedWordCount && matches < overlap)
    }

    /// Cuántas de las primeras palabras coinciden, en su sitio, con `reference`.
    private static func matchCount(_ words: [WordConfidence], _ reference: [String]) -> Int {
        let overlap = min(words.count, reference.count)
        return (0..<overlap).filter { normalized(words[$0].word) == reference[$0] }.count
    }

    /// El texto empieza por TODO lo traducido en este reconocimiento (con alguna palabra rehecha
    /// como mucho la mitad; exacto si es muy corto, para no confundir "Yes" con otra frase que
    /// empiece por "Yes").
    private func containsFullHistory(_ words: [WordConfidence]) -> Bool {
        let history = committedHistory
        guard !history.isEmpty, words.count >= history.count else { return false }
        let matches = Self.matchCount(words, history)
        return history.count < 3 ? matches == history.count : matches * 2 >= history.count
    }

    private static func normalized(_ word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func uncertain(_ words: [WordConfidence]) -> [String] {
        words.filter { $0.confidence > 0 && $0.confidence < uncertaintyThreshold }.map(\.word)
    }

    private func handle(phrase: Int, text: String?, isFinal: Bool, words: [WordConfidence], errorDescription: String?) {
        // Resultado de un reconocimiento ya cerrado: se ignora (su frase ya se tradujo).
        guard phrase == phraseNumber else { return }
        if let text {
            if containsFullHistory(words) {
                // Ha vuelto a dar el texto completo: lo ya traducido es todo el historial. Bug real
                // (23/10/2026): tras empezar de cero el contador estaba a 0, y al volver a hablar el
                // reconocedor devolvía la frase anterior + lo nuevo → se repetía la anterior.
                if committedWordCount != committedHistory.count {
                    print("[Traductor] Reconocimiento (\(direction.rawValue)): vuelve el texto completo, no se repite")
                    committedWordCount = committedHistory.count
                    committedWords = committedHistory
                }
            } else if transcriptionWasReset(words) {
                print("[Traductor] Reconocimiento (\(direction.rawValue)): el reconocedor empezó de cero tras una pausa")
                committedWordCount = 0
                committedWords = []
            }
            latestWords = words
            let pending = Self.pendingPart(of: text, words: words, after: committedWordCount)
            continuation.yield(isFinal ? .finalTranscript(pending) : .partialTranscript(pending))
            if pendingText.isEmpty, !pending.isEmpty {
                segmentStart = .now
            }
            pendingText = pending
            lastUpdateTime = .now
            if isFinal {
                // El reconocimiento ha terminado (p. ej. al soltar "Responder", o el límite de
                // ~1 minuto de Apple): aquí vienen las confianzas de cada palabra.
                let uncertainWords = Self.uncertain(Array(words.dropFirst(committedWordCount)))
                if let source = commitSegment(restart: true), !uncertainWords.isEmpty {
                    continuation.yield(.uncertainWords(source: source, words: uncertainWords))
                }
            } else if !pending.isEmpty {
                scheduleSegmentCommit(after: Self.pauseBeforeCommit(for: pending))
            }
        }
        // "No speech detected" llega cuando el reconocimiento no oye nada durante un rato: no es
        // un fallo que haya que enseñar.
        if let errorDescription {
            if !errorDescription.localizedCaseInsensitiveContains("no speech detected") {
                continuation.yield(.failure(.recognitionFailed(errorDescription)))
            }
            restartAfterRecognitionEnded()
        }
    }

    /// Un error en la frase en curso significa que su reconocimiento ha TERMINADO. Antes no se
    /// volvía a abrir y el motor se quedaba sordo hasta la renovación de los 50 s (o nunca): pasaba
    /// sobre todo tras "Responder hablando", porque mientras tanto este motor no recibe audio y
    /// el reconocedor acaba por silencio (bug 22/10/2026). Se reabre tras una pausa corta (para no
    /// entrar en bucle si el error se repite al instante), y lo que se hubiera oído se traduce.
    private func restartAfterRecognitionEnded() {
        guard !isFinishing, !isSuspended else { return }
        let endedPhrase = phraseNumber
        // Freno: si ya se reabrió hace menos de 2 s, esperar 2 s (si algo lo corta una y otra vez,
        // no entrar en un bucle que además corte a otros reconocimientos).
        let now = ContinuousClock.now
        let recentlyRestarted = lastAutoRestartAt.map { $0.duration(to: now) < .seconds(2) } ?? false
        let delay: Duration = recentlyRestarted ? .seconds(2) : .milliseconds(300)
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !self.isFinishing, !self.isSuspended, self.phraseNumber == endedPhrase else { return }
            self.lastAutoRestartAt = .now
            print("[Traductor] Reconocimiento (\(self.direction.rawValue)): había terminado solo, se reabre")
            if self.pendingText.isEmpty {
                self.restartRecognitionUnlessFinishing()
            } else {
                self.commitSegment(restart: true)
            }
        }
    }

    /// Volver a escuchar desde cero, ya: tras "Responder hablando" (este motor ha estado unos
    /// segundos sin audio y su reconocimiento puede haber caducado). Lo que hubiera a medias se
    /// descarta (era silencio o el eco de la respuesta).
    /// Dejar de reconocer mientras otro motor lo hace ("Responder hablando"). Lo que la otra
    /// persona estuviera diciendo a medias se traduce antes de suspender.
    func suspendListening() {
        guard !isFinishing, !isSuspended else { return }
        print("[Traductor] Reconocimiento (\(direction.rawValue)): se suspende")
        isSuspended = true
        renewalTask?.cancel()
        renewalTask = nil
        segmentTask?.cancel()
        segmentTask = nil
        // Lo dicho a medias se traduce, y el reconocimiento se cancela (sin reabrir: está
        // suspendido).
        commitSegment()
        endRecognition()
    }

    func resumeListening() {
        isSuspended = false
        guard !isFinishing else { return }
        print("[Traductor] Reconocimiento (\(direction.rawValue)): se reabre tras la respuesta")
        segmentTask?.cancel()
        segmentTask = nil
        pendingText = ""
        segmentStart = nil
        endRecognition()
        beginRecognition()
        if renewalTask == nil {
            scheduleRenewal()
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
    /// Si la frase ya termina en `?`/`!` (`questionPause`) o en `.` (`periodPause`), la espera se
    /// acorta en vez de los 700 ms fijos: es la parte más grande del retraso percibido (paso 3 de MEJORAS.md).
    private func scheduleSegmentCommit(after pause: Duration) {
        segmentTask?.cancel()
        segmentTask = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            self?.commitSegment()
        }
    }

    private static func pauseBeforeCommit(for text: String) -> Duration {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return silencePause }
        if "?!".contains(last) { return questionPause }
        guard last == "." else { return silencePause }
        let lastWord = trimmed.split(separator: " ").last.map { $0.lowercased() } ?? ""
        return abbreviations.contains(lastWord) ? silencePause : periodPause
    }

    /// Cierra la frase en curso y la manda a traducir. Devuelve el texto (`nil` si no había nada).
    ///
    /// `restart`: cerrar también el reconocimiento y abrir uno nuevo. Solo cuando hace falta (el
    /// reconocimiento ha terminado, o la renovación por el límite de ~1 minuto); al cerrar una
    /// frase normal, el reconocimiento SIGUE (continuo) y solo se apunta hasta qué palabra se ha
    /// traducido.
    @discardableResult
    private func commitSegment(restart: Bool = false) -> String? {
        segmentTask?.cancel()
        segmentTask = nil
        let text = pendingText.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingText = ""
        committedHistory += latestWords.dropFirst(committedWordCount).map { Self.normalized($0.word) }
        committedWordCount = latestWords.count
        committedWords = latestWords.map { Self.normalized($0.word) }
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
            if restart {
                restartRecognitionUnlessFinishing()
            }
            return nil
        }
        // No se cancela la frase anterior: se encolan en orden (tanto `TranslationBridge` como
        // `AVSpeechSynthesizer` procesan/hablan una detrás de otra en el orden en que llegan),
        // así se oye todo lo dicho aunque vaya con algo de retraso, en vez de perder frases
        // intermedias cuando se habla sin pausas largas.
        Task {
            do {
                let translateStart = ContinuousClock.now
                let translated = try await TranslationBridge.bridge(for: direction).translate(text)
                continuation.yield(.stageLatency(.translation, translateStart.duration(to: .now)))
                continuation.yield(.translatedText(source: text, target: translated))
                if speaksTranslation {
                    synthesize(translated, phraseEndedAt: phraseEndedAt)
                }
            } catch {
                continuation.yield(.failure(.translationFailed(error.localizedDescription)))
            }
        }
        if restart {
            restartRecognitionUnlessFinishing()
        }
        return text
    }

    /// Cierra el reconocimiento y abre uno nuevo, salvo si el usuario ya ha dicho que terminó
    /// (`finishSpeaking()`) o está suspendido.
    ///
    /// El anterior se cancela AL MOMENTO. Antes (paso 11, palabras dudosas) se dejaba vivo 2 s
    /// para recibir sus confianzas, pero el iPhone solo permite un reconocimiento activo a la vez:
    /// le quitaba el sitio al nuevo justo cuando empezaba la frase siguiente, y se perdía su
    /// principio (bug 22/10/2026).
    private func restartRecognitionUnlessFinishing() {
        endRecognition()
        if !isFinishing && !isSuspended {
            beginRecognition()
        }
    }

    /// `nonisolated` para que el cierre que recibe cada buffer no se infiera aislado al main
    /// actor (la misma lección que `requestAuthorization()`): ese cierre lo invoca
    /// `AVSpeechSynthesizer` desde un hilo interno propio, no desde el main actor.
    nonisolated private func synthesize(_ text: String, phraseEndedAt: ContinuousClock.Instant) {
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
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
            continuation.yield(.synthesizedAudio(pcmBuffer, phraseEndedAt: isFirstBuffer ? phraseEndedAt : nil))
        }
    }

    /// `AVSpeechSynthesisVoice(language:)` coge una voz "default" (la de peor calidad) aunque el
    /// usuario ya se haya descargado una "enhanced"/"premium" en Ajustes. Busca entre las voces
    /// instaladas del idioma de destino y se queda con la de mejor calidad disponible. Se calcula
    /// una vez por motor (en `init`), no en cada frase.
    ///
    /// Recorrer las voces instaladas es lento (con muchas voces descargadas, lo bastante para
    /// congelar la pantalla). Por eso se calcula **una vez por idioma** (`static let`, que Swift
    /// inicializa una sola vez y de forma segura entre hilos) y se precalcula en segundo plano al
    /// abrir la app (`prewarmVoices()`). Bug real (22/10/2026): calcularlo en cada `init` hacía que
    /// el botón Iniciar se quedara en blanco un momento antes de ponerse verde.
    // `nonisolated` sin `unsafe`: en el SDK de iOS 26 `AVSpeechSynthesisVoice` ya es `Sendable`
    // (Xcode avisaba de que el `unsafe` sobraba).
    private nonisolated static let spanishVoice = bestVoice(for: .englishToSpanish)
    private nonisolated static let englishVoice = bestVoice(for: .spanishToEnglish)

    nonisolated static func cachedVoice(for direction: TranslationDirection) -> AVSpeechSynthesisVoice? {
        direction == .englishToSpanish ? spanishVoice : englishVoice
    }

    /// Al abrir la app, fuera del hilo principal: así al pulsar Iniciar la voz ya está elegida.
    nonisolated static func prewarmVoices() {
        _ = spanishVoice
        _ = englishVoice
    }

    private nonisolated static func bestVoice(for direction: TranslationDirection) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(direction.voiceLanguagePrefix) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: direction.fallbackVoiceLanguage)
    }

    private func endRecognition() {
        // Lo que llegue después del reconocimiento cerrado se ignora (`handle`). Bug real
        // (23/10/2026): al pulsar "Responder", `endAudio()` hacía que el reconocedor diera un
        // último resultado con TODO lo dicho, que llegaba aún con el mismo número y se volvía a
        // traducir — sonaba una frase de antes.
        phraseNumber += 1
        request?.endAudio()
        recognitionTask?.cancel()
        request = nil
        recognitionTask = nil
    }

    /// Apple limita cada reconocimiento a ~1 minuto: cada 50 s se cierra y se abre otro. Si en
    /// ese momento se está hablando, se espera (hasta 8 s) a que acabe la frase, para no
    /// cortarla.
    private func scheduleRenewal() {
        renewalTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(50))
                var waited = 0
                while !Task.isCancelled, let self, !self.pendingText.isEmpty, waited < 8 {
                    try? await Task.sleep(for: .seconds(1))
                    waited += 1
                }
                guard !Task.isCancelled, let self else { return }
                self.commitSegment(restart: true)
            }
        }
    }
}
