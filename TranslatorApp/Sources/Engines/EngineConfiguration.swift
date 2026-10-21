/// Single switch point between translation engines.
///
/// Changing which engine runs is changing the one line in `makeCurrentEngine()` — nothing else
/// in the app (UI, audio capture, playback) references `OnDeviceEngine` or `HomeServerEngine`
/// directly.
enum EngineConfiguration {
    @MainActor
    static func makeCurrentEngine() -> any TranslationEngine {
        OnDeviceEngine()
    }
}
