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

    /// El motor de la sesión normal: escucha a la otra persona en inglés y traduce al español.
    @MainActor
    static func makeCurrentEngine() -> any TranslationEngine {
        makeEngine(direction: .englishToSpanish)
    }

    /// Cualquier sentido: el contrario (español → inglés) es para "Responder hablando" y el modo
    /// de dos iPhones.
    /// `speaksTranslation: false` para el modo de dos iPhones (la voz la pone el otro iPhone).
    @MainActor
    static func makeEngine(direction: TranslationDirection, speaksTranslation: Bool = true) -> any TranslationEngine {
        if preferSpeechAnalyzer, #available(iOS 26.0, *) {
            return SpeechAnalyzerEngine(direction: direction, speaksTranslation: speaksTranslation)
        }
        return OnDeviceEngine(direction: direction, speaksTranslation: speaksTranslation)
    }
}
