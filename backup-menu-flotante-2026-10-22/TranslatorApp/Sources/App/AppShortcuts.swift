import AppIntents
import Observation

/// Iniciar o detener la traducción sin tocar la pantalla: desde Siri, la app Atajos o el botón
/// de Acción del iPhone (Ajustes → Botón de Acción → Atajo → Traductor). Paso 8 de
/// docs/MEJORAS.md.
///
/// `openAppWhenRun`: la app tiene que pasar a primer plano, porque iOS no deja empezar a grabar
/// el micrófono desde segundo plano.
///
/// `nonisolated` (el proyecto aísla todo al main actor por defecto): los requisitos estáticos de
/// `AppIntent` no están aislados; solo `perform()` necesita el main actor.
nonisolated struct ToggleTranslationIntent: AppIntent {
    // `static let` con literal: el extractor de metadatos de App Intents (en tiempo de
    // compilación) necesita leer el título como constante. `LocalizedStringResource` es
    // `Sendable`, así que Swift 6 lo acepta.
    static let title: LocalizedStringResource = "Iniciar o detener traducción"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppCommands.shared.requestToggle()
        return .result()
    }
}

/// Hace que el atajo aparezca solo en Atajos, en Spotlight y en el selector del botón de Acción,
/// sin que el usuario tenga que crearlo a mano.
nonisolated struct TranslatorShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleTranslationIntent(),
            phrases: [
                "Traducir con \(.applicationName)",
                "Iniciar \(.applicationName)",
                "Start \(.applicationName)",
            ],
            shortTitle: "Traducir",
            systemImageName: "waveform"
        )
    }
}

/// Puente entre los atajos (que no tienen acceso a la pantalla) y `ContentView`, que es quien
/// tiene el `SessionViewModel`. El atajo apunta una petición y `ContentView` la recoge: al
/// cambiar el contador si la app ya estaba abierta, o al aparecer si el atajo la ha abierto en
/// frío (en ese caso `perform()` puede correr antes de que exista la pantalla).
@MainActor
@Observable
final class AppCommands {
    static let shared = AppCommands()

    private(set) var pendingToggles = 0

    func requestToggle() {
        pendingToggles += 1
    }

    /// Devuelve si había alguna petición pendiente y la marca como atendida. Varias seguidas
    /// cuentan como una sola (no tiene sentido iniciar y detener en el mismo instante).
    func consumeToggle() -> Bool {
        guard pendingToggles > 0 else { return false }
        pendingToggles = 0
        return true
    }
}
