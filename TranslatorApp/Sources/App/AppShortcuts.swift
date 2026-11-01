import AppIntents

/// Iniciar o detener la traducción sin tocar la pantalla: desde Siri, la app Atajos o el botón
/// de Acción del iPhone (Ajustes → Botón de Acción → Atajo → Traductor). Paso 8 de
/// docs/MEJORAS.md. El intent y `AppCommands` están en `Shared/TranslationIntents.swift` (también
/// los usa el botón del Centro de Control).
///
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
            systemImageName: "translate"
        )
    }
}
