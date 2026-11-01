import AppIntents
import SwiftUI
import WidgetKit

/// Botón del Centro de Control (y de la pantalla de bloqueo, en lugar de la linterna o la cámara):
/// inicia o detiene la traducción sin abrir la app (la conversación se sigue en la Live
/// Activity). Lanza el mismo `ToggleTranslationIntent` que Siri y el botón de Acción.
///
/// Cada botón lleva su idioma, elegido al añadirlo (`TranslationControlConfiguration`; iOS lo
/// pregunta al añadirlo y se cambia manteniendo pulsado → editar). Sin idioma, el último usado.
/// Icono `translate` (el 文A de Apple) en vez de la onda (01/11/2026).
///
/// Es un botón y no un interruptor encendido/apagado: para saber si la app está escuchando, el
/// control necesitaría compartir datos con la app (App Group), y eso puede no estar disponible
/// con la cuenta gratuita.
struct TranslationControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(
            kind: "com.example.traductor.control.toggle",
            intent: TranslationControlConfiguration.self
        ) { configuration in
            ControlWidgetButton(action: ToggleTranslationIntent(language: configuration.language)) {
                Label(
                    configuration.language.map { "Traducir · \($0.shortName)" } ?? "Traducir",
                    systemImage: "translate"
                )
            }
        }
        .promptsForUserConfiguration()
        .displayName("Traducir")
        .description("Inicia o detiene la traducción, con el idioma que elijas.")
    }
}
