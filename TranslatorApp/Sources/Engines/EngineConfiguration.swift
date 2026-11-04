/// Single switch point between translation engines.
///
/// Changing which engine runs is changing the one line in `makeCurrentEngine()` — nothing else
/// in the app (UI, audio capture, playback) references `OnDeviceEngine` or `HomeServerEngine`
/// directly.
enum EngineConfiguration {
    /// `true`: en iOS 26+ se reconoce con `SpeechAnalyzerEngine` (la API del Traducir de Apple,
    /// 2º intento del paso 6). `false`: el motor de siempre (`OnDeviceEngine`), para comparar o si
    /// el nuevo falla.
    static let preferSpeechAnalyzer = true

    /// Clave de "Detectar idioma" (menú lateral): se lee al pulsar Iniciar.
    static let autoDetectLanguageKey = "autoDetectLanguage"
    /// "Solo subtítulos" (menú lateral): la traducción solo se lee, no suena. Se aplica al momento.
    static let subtitlesOnlyKey = "subtitlesOnly"

    /// "Detectar idioma" necesita `SpeechAnalyzerEngine` (varios reconocedores a la vez).
    static var isAutoDetectAvailable: Bool {
        // Whisper no da texto mientras se habla: no puede competir frase a frase con el otro.
        if ConversationLanguage.current.isExternal || ConversationLanguage.mine.isExternal {
            return false
        }
        if preferSpeechAnalyzer, #available(iOS 26.0, *) {
            return true
        }
        return false
    }

    /// Inglés y español a la vez sobre el mismo audio: en cada frase gana el reconocedor más
    /// seguro. `nil` si no está disponible.
    @MainActor
    static func makeAutoDetectEngine() -> (any TranslationEngine)? {
        guard isAutoDetectAvailable else { return nil }
        if preferSpeechAnalyzer, #available(iOS 26.0, *) {
            return SpeechAnalyzerEngine(directions: [.otherToMine, .mineToOther])
        }
        return nil
    }

    /// El motor de la sesión normal: escucha a la otra persona en su idioma y traduce al español.
    @MainActor
    static func makeCurrentEngine() -> any TranslationEngine {
        makeEngine(direction: .otherToMine)
    }

    /// Cualquier sentido: el contrario (español → el otro idioma) es para "Responder hablando" y el modo
    /// de dos iPhones.
    /// `speaksTranslation: false` para el modo de dos iPhones (la voz la pone el otro iPhone).
    @MainActor
    static func makeEngine(direction: TranslationDirection, speaksTranslation: Bool = true) -> any TranslationEngine {
        if direction.sourceLanguage.isExternal {
            return WhisperEngine(direction: direction, speaksTranslation: speaksTranslation)
        }
        if preferSpeechAnalyzer, #available(iOS 26.0, *) {
            return SpeechAnalyzerEngine(direction: direction, speaksTranslation: speaksTranslation)
        }
        return OnDeviceEngine(direction: direction, speaksTranslation: speaksTranslation)
    }
}
