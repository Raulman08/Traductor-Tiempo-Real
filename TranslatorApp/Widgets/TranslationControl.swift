import AppIntents
import SwiftUI
import WidgetKit

/// Botón del Centro de Control (y de la pantalla de bloqueo, en lugar de la linterna o la cámara):
/// abre la app, donde se eligen los idiomas y se pulsa Iniciar (decisión del usuario, 01/11/2026;
/// antes empezaba en segundo plano, y luego un botón por idioma, poco práctico). Icono `translate`
/// (el 文A de Apple).
struct TranslationControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.example.traductor.control.toggle") {
            ControlWidgetButton(action: OpenTranslatorIntent()) {
                Label("Traducir", systemImage: "translate")
            }
        }
        .displayName("Traducir")
        .description("Abre el traductor.")
    }
}
