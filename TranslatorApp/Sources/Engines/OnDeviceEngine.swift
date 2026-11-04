import AVFoundation
import os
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

    /// Cada reconocimiento (uno por frase) lleva un número: los resultados que lleguen de uno ya
    /// cerrado se ignoran.
    ///
    /// Se probó un reconocimiento CONTINUO (sin reiniciar en cada frase, 22-23/10/2026) y se
    /// descartó: tras cada pausa el reconocedor unas veces empieza el texto de cero y otras
    /// vuelve a dar el texto completo, sin avisar, y saber qué parte ya se había traducido
    /// fallaba (sordo tras la primera frase, frases repetidas). Lo que hacía perder el principio
    /// de la frase siguiente se resuelve con el audio reciente (`AudioState`).
    private var phraseNumber = 0
    /// Por debajo de esto una palabra se marca como dudosa. Las confianzas del reconocedor van de
    /// 0 a 1; 0 significa "sin dato" (resultados parciales) y no cuenta como dudosa.
    private static let uncertaintyThreshold: Float = 0.5

    /// `write(_:toBufferCallback:)` invoca el callback desde un hilo interno de AVSpeechSynthesis,
    /// no el main actor — necesita `nonisolated(unsafe)` para poder tocarlo
    /// desde el método `nonisolated` que registra ese callback.
    private nonisolated(unsafe) let synthesizer = AVSpeechSynthesizer()

    /// Lo que comparten `submit(_:)` (hilo de audio en tiempo real) y el main actor
    /// (`beginRecognition`/`endRecognition`), con lock: así el audio reciente se pasa al
    /// reconocimiento nuevo sin que se cuele en medio (ni desordenado) un búfer del micro.
    nonisolated private struct AudioState: @unchecked Sendable {
        var request: SFSpeechAudioBufferRecognitionRequest?
        /// Copias del último `recentAudioSeconds` de audio. Al abrir el reconocimiento de la
        /// frase siguiente se le pasa lo que sonó tras la última palabra reconocida: si la persona
        /// ya había empezado a hablar mientras se cerraba la frase anterior, ese audio iba al
        /// reconocimiento que se cancelaba y se perdía la primera palabra (bug 23/10/2026).
        var recent: [(at: ContinuousClock.Instant, buffer: AVAudioPCMBuffer)] = []
    }
    private nonisolated let audioState = OSAllocatedUnfairLock(initialState: AudioState())
    private nonisolated static let recentAudioSeconds: Duration = .milliseconds(1500)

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

    init(direction: TranslationDirection = .otherToMine, speaksTranslation: Bool = true) {
        self.direction = direction
        self.speaksTranslation = speaksTranslation
        voice = Self.cachedVoice(for: direction)
        (events, continuation) = AsyncStream.makeStream()
    }

    func start() async throws {
        let authStatus = await requestAuthorization()
        guard authStatus == .authorized else {
            throw TranslationEngineError.recognitionFailed(
                String(localized: "Permiso de reconocimiento de voz denegado. Actívalo en Ajustes → Privacidad.")
            )
        }
        // Fuera del hilo principal: crear el reconocedor carga el modelo de idioma y puede
        // tardar; en el main actor congelaba la animación del botón Iniciar (bug 22/10/2026).
        let recognizer = await Self.makeRecognizer(locale: direction.recognitionLocale)
        guard let recognizer, recognizer.isAvailable else {
            throw TranslationEngineError.recognitionFailed(
                String(localized: "El reconocimiento de voz en \(direction.sourceLanguage.name) no está disponible en este dispositivo.")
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
        audioState.withLockUnchecked { $0.request?.endAudio() }
        segmentTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            self?.commitSegment()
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
        let copy = VoiceActivityGate.copy(buffer)
        let now = ContinuousClock.now
        audioState.withLockUnchecked { state in
            state.request?.append(buffer)
            guard let copy else { return }
            state.recent.append((now, copy))
            state.recent.removeAll { $0.at.duration(to: now) > Self.recentAudioSeconds }
        }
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

    /// `replayingSince`: pasar primero al reconocimiento nuevo el audio reciente desde ese momento
    /// (ver `AudioState.recent`).
    private func beginRecognition(replayingSince replayStart: ContinuousClock.Instant? = nil) {
        let newRequest = SFSpeechAudioBufferRecognitionRequest()
        newRequest.shouldReportPartialResults = true
        newRequest.requiresOnDeviceRecognition = true
        // Con puntuación, el fin de frase se detecta antes (ver `pauseBeforeCommit(for:)`) y la
        // traducción recibe frases con su punto o interrogación, que traduce mejor.
        newRequest.addsPunctuation = true
        // Glosario personal (paso 4 de MEJORAS.md): se relee en cada frase, así que lo que el
        // usuario añada a mitad de sesión se aplica desde la frase siguiente.
        newRequest.contextualStrings = GlossaryStore.savedTerms()
        audioState.withLockUnchecked { state in
            state.request = newRequest
            guard let replayStart else { return }
            let replay = state.recent.filter { $0.at > replayStart }
            replay.forEach { newRequest.append($0.buffer) }
            if !replay.isEmpty {
                print("[Traductor] Reconocimiento: se le pasan \(replay.count) búferes de audio reciente")
            }
        }
        phraseNumber += 1
        let phrase = phraseNumber

        recognitionTask = recognizer?.recognitionTask(with: newRequest) { [weak self] result, error in
            // Solo se extraen valores Sendable (String/Bool/Float) del resultado antes de saltar
            // al main actor — `SFSpeechRecognitionResult`/`Error` no están auditados como Sendable.
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let words = result?.bestTranscription.segments.map { WordConfidence(word: $0.substring, confidence: $0.confidence) } ?? []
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
    }

    private static func uncertain(_ words: [WordConfidence]) -> [String] {
        words.filter { $0.confidence > 0 && $0.confidence < uncertaintyThreshold }.map(\.word)
    }

    private func handle(phrase: Int, text: String?, isFinal: Bool, words: [WordConfidence], errorDescription: String?) {
        // Resultado de un reconocimiento ya cerrado: se ignora (su frase ya se tradujo).
        guard phrase == phraseNumber else { return }
        if let text {
            continuation.yield(isFinal ? .finalTranscript(text) : .partialTranscript(text))
            if pendingText.isEmpty, !text.isEmpty {
                segmentStart = .now
            }
            pendingText = text
            lastUpdateTime = .now
            if isFinal {
                // El definitivo llegó antes de cerrar la frase por pausa (p. ej. al soltar
                // "Responder"): aquí vienen las confianzas de cada palabra.
                let uncertainWords = Self.uncertain(words)
                if let source = commitSegment(), !uncertainWords.isEmpty {
                    continuation.yield(.uncertainWords(source: source, words: uncertainWords))
                }
            } else {
                scheduleSegmentCommit(after: Self.pauseBeforeCommit(for: text))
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
                self.commitSegment()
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

    /// También la usa `SpeechAnalyzerEngine`, para que los dos motores corten igual.
    static func pauseBeforeCommit(for text: String) -> Duration {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return silencePause }
        // También los signos de ancho completo del chino y el japonés (？！。).
        if "?!？！".contains(last) { return questionPause }
        if last == "。" { return periodPause }
        guard last == "." else { return silencePause }
        let lastWord = trimmed.split(separator: " ").last.map { $0.lowercased() } ?? ""
        return abbreviations.contains(lastWord) ? silencePause : periodPause
    }

    /// Cierra la frase en curso, la manda a traducir y abre el reconocimiento de la siguiente.
    /// Devuelve el texto (`nil` si no había nada).
    @discardableResult
    private func commitSegment() -> String? {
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
            restartRecognitionUnlessFinishing()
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
                continuation.yield(.translatedText(source: text, target: translated, direction: direction))
                if speaksTranslation {
                    synthesize(translated, phraseEndedAt: phraseEndedAt)
                }
            } catch {
                continuation.yield(.failure(.translationFailed(error.localizedDescription)))
            }
        }
        restartRecognitionUnlessFinishing()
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
            // Lo que sonó desde la última palabra reconocida (la pausa y, si la persona ya había
            // seguido hablando, el principio de la frase siguiente).
            beginRecognition(replayingSince: lastUpdateTime)
        }
    }

    /// `nonisolated` para que el cierre que recibe cada buffer no se infiera aislado al main
    /// actor (la misma lección que `requestAuthorization()`): ese cierre lo invoca
    /// `AVSpeechSynthesizer` desde un hilo interno propio, no desde el main actor.
    nonisolated private func synthesize(_ text: String, phraseEndedAt: ContinuousClock.Instant) {
        guard !text.isEmpty, direction.targetLanguage.hasVoice else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let continuation = continuation
        let direction = direction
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

    /// `AVSpeechSynthesisVoice(language:)` coge una voz "default" (la de peor calidad) aunque el
    /// usuario ya se haya descargado una "enhanced"/"premium" en Ajustes. Busca entre las voces
    /// instaladas del idioma de destino y se queda con la de mejor calidad disponible. Se calcula
    /// una vez por motor (en `init`), no en cada frase.
    ///
    /// Recorrer las voces instaladas es lento (con muchas voces descargadas, lo bastante para
    /// congelar la pantalla). Por eso se calcula **una vez por idioma** y se guarda (`voiceCache`),
    /// y se precalcula en segundo plano al abrir la app (`prewarmVoices()`). Bug real
    /// (22/10/2026): calcularlo en cada `init` hacía que el botón Iniciar se quedara en blanco un
    /// momento antes de ponerse verde. Antes eran dos `static let` (español e inglés); con el
    /// idioma de la otra persona a elegir (23/10/2026), un diccionario por idioma.
    private nonisolated static let voiceCache = OSAllocatedUnfairLock<[String: AVSpeechSynthesisVoice]>(initialState: [:])
    /// Las voces se buscan de una en una. Sospechoso de que la app se colgara al pulsar Iniciar
    /// nada más abrirla (26/10/2026): el precalentamiento en segundo plano y el arranque de la
    /// conversación pedían a la vez la lista de voces a iOS (lenta, y no pensada para eso). Con
    /// los `static let` de antes Swift ya lo hacía de uno en uno; así se recupera: quien llega
    /// segundo espera y usa la voz ya encontrada.
    private nonisolated static let voiceSearch = NSLock()

    nonisolated static func cachedVoice(for direction: TranslationDirection) -> AVSpeechSynthesisVoice? {
        cachedVoice(identifier: direction.voiceLocaleIdentifier)
    }

    /// Para un idioma concreto ("en-US"), p. ej. el Repaso, que es en inglés con cualquier idioma
    /// elegido.
    nonisolated static func cachedVoice(identifier: String) -> AVSpeechSynthesisVoice? {
        if let cached = voiceCache.withLock({ $0[identifier] }) { return cached }
        voiceSearch.lock()
        defer { voiceSearch.unlock() }
        // Mientras se esperaba, otro puede haberla encontrado ya.
        if let cached = voiceCache.withLock({ $0[identifier] }) { return cached }
        guard let voice = bestVoice(for: identifier) else { return nil }
        voiceCache.withLock { $0[identifier] = voice }
        return voice
    }

    /// Al abrir la app, fuera del hilo principal: así al pulsar Iniciar la voz ya está elegida.
    nonisolated static func prewarmVoices() {
        for direction in TranslationDirection.allCases {
            _ = cachedVoice(for: direction)
        }
    }

    /// La de mejor calidad de esa región ("es-ES", "zh-CN") y, si no hay, de cualquier región del
    /// idioma (para el chino de China no vale una voz de Hong Kong, que es cantonés: por eso
    /// primero la región).
    private nonisolated static func bestVoice(for identifier: String) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        let code = Locale(identifier: identifier).language.languageCode?.identifier ?? identifier
        let normalized = identifier.replacingOccurrences(of: "_", with: "-")
        let sameRegion = voices.filter { $0.language == normalized }
        let sameLanguage = voices.filter { Locale(identifier: $0.language).language.languageCode?.identifier == code }
        let candidates = sameRegion.isEmpty ? sameLanguage : sameRegion
        return candidates.max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: normalized)
    }

    private func endRecognition() {
        // Lo que llegue después del reconocimiento cerrado se ignora (`handle`). Bug real
        // (23/10/2026): al pulsar "Responder", `endAudio()` hacía que el reconocedor diera un
        // último resultado con TODO lo dicho, que llegaba aún con el mismo número y se volvía a
        // traducir — sonaba una frase de antes.
        phraseNumber += 1
        audioState.withLockUnchecked { state in
            state.request?.endAudio()
            state.request = nil
        }
        recognitionTask?.cancel()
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
                self.commitSegment()
            }
        }
    }
}
