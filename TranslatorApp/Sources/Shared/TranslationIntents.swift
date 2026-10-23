import ActivityKit
import AppIntents

/// Órdenes que llegan desde fuera de la pantalla de la app: Siri, Atajos, el botón de Acción, el
/// botón del Centro de Control y los botones de la Live Activity. Este archivo va en la app y en
/// la extensión de widgets (los botones de los widgets necesitan el tipo del intent), pero
/// `perform()` se ejecuta siempre en la app:
/// - `openAppWhenRun`: la app pasa a primer plano (iOS no deja empezar a grabar el micrófono
///   desde segundo plano).
/// - `LiveActivityIntent`: se ejecuta en la app aunque esté en segundo plano, sin abrirla.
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
        AppCommands.shared.send(.toggle)
        return .result()
    }
}

/// Botón "Pausa" de la Live Activity: deja de escuchar sin abrir la app.
nonisolated struct PauseTranslationIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pausar traducción"

    @MainActor
    func perform() async throws -> some IntentResult {
        if !AppCommands.shared.send(.pause) {
            await TranslationActivityAttributes.endAll()
        }
        return .result()
    }
}

/// Botón "Detener" de la Live Activity: termina y guarda la conversación sin abrir la app.
nonisolated struct StopTranslationIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Detener traducción"

    @MainActor
    func perform() async throws -> some IntentResult {
        // Sin app en marcha que la reciba (se cerró de golpe), la Live Activity se ha quedado
        // huérfana: se quita.
        if !AppCommands.shared.send(.stop) {
            await TranslationActivityAttributes.endAll()
        }
        return .result()
    }
}

/// Botón "Reanudar" de la Live Activity. Abre la app: volver a escuchar es empezar a grabar el
/// micrófono, y eso iOS solo lo deja en primer plano (pide desbloquear el iPhone).
nonisolated struct ResumeTranslationIntent: AppIntent {
    static let title: LocalizedStringResource = "Reanudar traducción"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppCommands.shared.send(.resume)
        return .result()
    }
}

/// Puente entre los intents (que no tienen acceso a la pantalla) y `ContentView`, que es quien
/// tiene el `SessionViewModel` y registra `handler` al aparecer. Si un intent abre la app en frío,
/// `perform()` puede correr antes de que exista la pantalla: la orden se guarda y se atiende al
/// registrar el handler.
///
/// Antes `ContentView` miraba un contador con `.onChange`; con los botones de la Live Activity la
/// orden llega con la app en segundo plano, donde SwiftUI puede no redibujar, así que ahora se
/// llama directamente al handler.
@MainActor
final class AppCommands {
    enum Command: Sendable {
        case toggle
        case pause
        case resume
        case stop
    }

    static let shared = AppCommands()

    /// Solo la última: varias seguidas antes de que exista la pantalla cuentan como una (no tiene
    /// sentido iniciar y detener en el mismo instante).
    private var pending: Command?

    var handler: ((Command) -> Void)? {
        didSet {
            guard let handler, let command = pending else { return }
            pending = nil
            handler(command)
        }
    }

    /// Devuelve si había alguien para atenderla ya (si no, queda pendiente).
    @discardableResult
    func send(_ command: Command) -> Bool {
        guard let handler else {
            pending = command
            return false
        }
        handler(command)
        return true
    }
}
