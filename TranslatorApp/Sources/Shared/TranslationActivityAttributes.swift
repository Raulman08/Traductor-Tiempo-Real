import ActivityKit
import Foundation

/// Datos de la Live Activity (pantalla de bloqueo y Dynamic Island) de una conversación. Este
/// archivo va en la app y en la extensión de widgets: la app la crea y la actualiza
/// (`LiveActivityController`), la extensión la dibuja (`TranslationLiveActivity`).
///
/// `nonisolated` (el proyecto aísla todo al main actor por defecto): ActivityKit codifica estos
/// datos fuera del main actor.
nonisolated struct TranslationActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable {
        enum Status: String, Codable, Hashable {
            case listening
            case paused
        }

        var status: Status
        /// Última frase traducida (vacía hasta la primera).
        var original: String
        var translation: String
        /// La dijo el usuario (Responder, "Detectar idioma") y no la otra persona.
        var isMine: Bool
    }

    /// Cuándo empezó la conversación, para el contador de tiempo.
    var startedAt: Date
}

extension TranslationActivityAttributes {
    /// Cierra todas las de la app: al abrirla (una que quedó de una sesión que se cerró de golpe)
    /// o al pulsar Detener en una cuya app ya no está en marcha.
    static func endAll() async {
        for activity in Activity<TranslationActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
