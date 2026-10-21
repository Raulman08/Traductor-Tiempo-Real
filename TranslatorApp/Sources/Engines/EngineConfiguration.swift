/// Single switch point between translation engines.
///
/// Changing which engine runs is changing this file — nothing else in the app (UI, audio
/// capture, playback) references `OnDeviceEngine`, `SpeechAnalyzerEngine` or `HomeServerEngine`
/// directly.
enum EngineConfiguration {
    /// `true`: en iOS 26+ reconoce el inglés con `SpeechAnalyzer` (`SpeechAnalyzerEngine`).
    /// `false`: `SFSpeechRecognizer` (`OnDeviceEngine`), el motor probado de la Fase 1.
    /// DESACTIVADO: en el iPhone (iOS 27.0.1) el motor nuevo tardaba mucho en mostrar el texto y
    /// dejó la app bloqueada sin responder a los botones. Ver docs/MEJORAS.md §6.
    static let preferSpeechAnalyzer = false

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
