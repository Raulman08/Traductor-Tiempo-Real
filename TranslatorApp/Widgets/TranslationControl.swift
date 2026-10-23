import AppIntents
import SwiftUI
import WidgetKit

/// Botón del Centro de Control (y de la pantalla de bloqueo, en lugar de la linterna o la cámara):
/// inicia o detiene la traducción sin abrir la app (la conversación se sigue en la Live
/// Activity). Lanza el mismo `ToggleTranslationIntent` que Siri y el botón de Acción.
///
/// Es un botón y no un interruptor encendido/apagado: para saber si la app está escuchando, el
/// control necesitaría compartir datos con la app (App Group), y eso puede no estar disponible
/// con la cuenta gratuita.
struct TranslationControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.example.traductor.control.toggle") {
            ControlWidgetButton(action: ToggleTranslationIntent()) {
                Label("Traducir", systemImage: "waveform")
            }
        }
        .displayName("Traducir")
        .description("Inicia o detiene la traducción.")
    }
}
