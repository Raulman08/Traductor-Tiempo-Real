import AVFoundation
import Observation
import Speech

/// Escucha al usuario decir una frase en inglés durante el repaso (paso 12 de docs/MEJORAS.md):
/// mientras mantiene pulsado el micrófono se reconoce lo que dice, y al soltar se espera el
/// resultado definitivo, que trae la confianza de cada palabra (para avisar de la
/// pronunciación). Mismo reconocedor que la traducción en vivo, en el iPhone y sin coste.
@MainActor
@Observable
final class SpeechPractice {
    /// Una palabra oída y lo seguro que estaba el reconocedor (0 = sin dato).
    /// `nonisolated`: se crea en el callback del reconocedor, fuera del main actor.
    nonisolated struct HeardWord: Sendable {
        let word: String
        let confidence: Float
    }

    private(set) var isListening = false
    /// Lo que va entendiendo, en vivo.
    private(set) var heardText = ""

    private var audio: AudioEngineManager?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var heardWords: [HeardWord] = []
    private var gotFinalResult = false
    private var finalResultWaiter: CheckedContinuation<Void, Never>?
    /// Para que el temporizador de un intento anterior no corte la espera del actual.
    private var attempt = 0

    func start() async throws {
        guard !isListening else { return }
        heardText = ""
        heardWords = []
        gotFinalResult = false
        try await AudioSessionConfigurator.activate()
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            throw TranslationEngineError.recognitionFailed("El reconocimiento de voz en inglés no está disponible ahora mismo.")
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        self.request = request

        let audio = AudioEngineManager()
        // `append(_:)` es seguro desde el hilo de audio (ver `OnDeviceEngine.request`).
        audio.onBuffer = { [request] buffer, _ in
            request.append(buffer)
        }
        try audio.start()
        self.audio = audio
        isListening = true

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            // Solo valores Sendable antes de saltar al main actor (igual que `OnDeviceEngine`).
            let text = result?.bestTranscription.formattedString
            let words = result?.bestTranscription.segments.map { HeardWord(word: $0.substring, confidence: $0.confidence) } ?? []
            let isDone = (result?.isFinal ?? false) || error != nil
            Task { @MainActor in
                self?.handle(text: text, words: words, isDone: isDone)
            }
        }
    }

    /// Botón soltado: deja de escuchar y espera (como mucho 1,5 s) el resultado definitivo.
    /// Devuelve las palabras oídas, con su confianza si llegó ese resultado.
    func finish() async -> (text: String, words: [HeardWord]) {
        guard isListening else { return (heardText, heardWords) }
        isListening = false
        audio?.stop()
        audio = nil
        request?.endAudio()
        if !gotFinalResult {
            attempt += 1
            let thisAttempt = attempt
            await withCheckedContinuation { continuation in
                finalResultWaiter = continuation
                Task {
                    try? await Task.sleep(for: .milliseconds(1500))
                    if attempt == thisAttempt {
                        resumeWaiter()
                    }
                }
            }
        }
        task?.cancel()
        task = nil
        request = nil
        return (heardText, heardWords)
    }

    /// Al cerrar el repaso a mitad de una escucha.
    func cancel() {
        isListening = false
        audio?.stop()
        audio = nil
        task?.cancel()
        task = nil
        request = nil
        resumeWaiter()
    }

    private func handle(text: String?, words: [HeardWord], isDone: Bool) {
        if let text {
            heardText = text
        }
        if !words.isEmpty {
            heardWords = words
        }
        if isDone {
            gotFinalResult = true
            resumeWaiter()
        }
    }

    private func resumeWaiter() {
        finalResultWaiter?.resume()
        finalResultWaiter = nil
    }
}

/// Compara lo que dijo el usuario con la frase correcta, palabra a palabra.
nonisolated enum PracticeScoring {
    struct Score: Sendable {
        /// Las palabras de la frase correcta tal como se muestran.
        let tokens: [String]
        /// Índices (en `tokens`) de las palabras que dijo bien.
        let matched: Set<Int>
        /// Índices de palabras dichas, pero que el reconocedor no tenía claras: pronunciación
        /// mejorable.
        let unclear: Set<Int>
        let isCorrect: Bool
    }

    /// Por encima de esto la frase cuenta como bien dicha: con frases cortas hay que decirlas
    /// enteras; en las largas se perdona alguna palabra suelta.
    private static let requiredRatio = 0.9
    private static let unclearConfidence: Float = 0.5

    static func score(target: String, heard: [SpeechPractice.HeardWord], heardText: String) -> Score {
        let tokens = target.split(separator: " ").map(String.init)
        // Cada palabra mostrada puede valer varias al comparar ("I'm" → "i am").
        var targetWords: [(word: String, token: Int)] = []
        for (index, token) in tokens.enumerated() {
            for word in expand(token) {
                targetWords.append((word, index))
            }
        }
        let heardSource = heard.isEmpty
            ? heardText.split(separator: " ").map { SpeechPractice.HeardWord(word: String($0), confidence: 0) }
            : heard
        var heardWords: [(word: String, confidence: Float)] = []
        for item in heardSource {
            for word in expand(item.word) {
                heardWords.append((word, item.confidence))
            }
        }

        let pairs = longestCommonSubsequence(targetWords.map(\.word), heardWords.map(\.word))
        var matchedWords = Set<Int>()
        var unclear = Set<Int>()
        for (targetIndex, heardIndex) in pairs {
            matchedWords.insert(targetIndex)
            let confidence = heardWords[heardIndex].confidence
            if confidence > 0 && confidence < unclearConfidence {
                unclear.insert(targetWords[targetIndex].token)
            }
        }
        // Una palabra mostrada está bien si todas sus partes lo están.
        var matched = Set<Int>()
        for index in tokens.indices {
            let parts = targetWords.indices.filter { targetWords[$0].token == index }
            if !parts.isEmpty && parts.allSatisfy(matchedWords.contains) {
                matched.insert(index)
            }
        }
        let ratio = targetWords.isEmpty ? 0 : Double(matchedWords.count) / Double(targetWords.count)
        return Score(tokens: tokens, matched: matched, unclear: unclear.intersection(matched), isCorrect: ratio >= requiredRatio)
    }

    /// Pares (índice en `a`, índice en `b`) de la subsecuencia común más larga: las palabras
    /// dichas en el orden correcto, perdonando palabras de más o de menos.
    private static func longestCommonSubsequence(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        guard !a.isEmpty, !b.isEmpty else { return [] }
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var pairs: [(Int, Int)] = []
        var i = 0
        var j = 0
        while i < a.count && j < b.count {
            if a[i] == b[j] {
                pairs.append((i, j))
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return pairs
    }

    /// Minúsculas, sin signos, contracciones desplegadas y números del 0 al 12 en palabras, para
    /// que "I'm" y "I am", o "2" y "two", cuenten igual.
    private static func expand(_ raw: String) -> [String] {
        let cleaned = raw.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "'")))
        guard !cleaned.isEmpty else { return [] }
        if let expansion = contractions[cleaned] {
            return expansion.split(separator: " ").map(String.init)
        }
        if let number = numbers[cleaned] {
            return [number]
        }
        let word = cleaned.replacingOccurrences(of: "'", with: "")
        return word.isEmpty ? [] : [word]
    }

    private static let contractions: [String: String] = [
        "i'm": "i am", "you're": "you are", "we're": "we are", "they're": "they are",
        "he's": "he is", "she's": "she is", "it's": "it is", "that's": "that is",
        "there's": "there is", "what's": "what is", "where's": "where is", "who's": "who is",
        "don't": "do not", "doesn't": "does not", "didn't": "did not", "can't": "can not",
        "cannot": "can not", "won't": "will not", "isn't": "is not", "aren't": "are not",
        "wasn't": "was not", "weren't": "were not", "haven't": "have not", "hasn't": "has not",
        "couldn't": "could not", "wouldn't": "would not", "shouldn't": "should not",
        "i'll": "i will", "you'll": "you will", "we'll": "we will", "they'll": "they will",
        "i've": "i have", "you've": "you have", "we've": "we have", "they've": "they have",
        "i'd": "i would", "you'd": "you would", "let's": "let us",
    ]

    private static let numbers: [String: String] = [
        "0": "zero", "1": "one", "2": "two", "3": "three", "4": "four", "5": "five", "6": "six",
        "7": "seven", "8": "eight", "9": "nine", "10": "ten", "11": "eleven", "12": "twelve",
    ]
}
