/// Single switch point between translation engines.
///
/// Changing which engine runs is changing this file — nothing else in the app (UI, audio
/// capture, playback) references `OnDeviceEngine`, `SpeechAnalyzerEngine` or `HomeServerEngine`
/// directly.
enum EngineConfiguration {
    /// `true`: en iOS 26+ reconoce el inglés con `SpeechAnalyzer` (`SpeechAnalyzerEngine`).
    /// `false`: `SFSpeechRecognizer` (`OnDeviceEngine`), el motor probado de la Fase 1. Sirve para
    /// comparar los dos con la medida de retraso — ver docs/MEJORAS.md §6.
    static let preferSpeechAnalyzer = true

    @MainActor
    static func makeCurrentEngine() -> any TranslationEngine {
        if preferSpeechAnalyzer {
            if #available(iOS 26.0, *) {
                return SpeechAnalyzerEngine()
            }
        }
        return OnDeviceEngine()
    }
}
