import ActivityKit
import AppIntents

/// Órdenes que llegan desde fuera de la pantalla de la app: Siri, Atajos, el botón de Acción, el
/// botón del Centro de Control y los botones de la Live Activity. Este archivo va en la app y en
/// la extensión de widgets (los botones de los widgets necesitan el tipo del intent), pero
/// `perform()` se ejecuta siempre en la app, en segundo plano, sin abrirla:
/// - `AudioRecordingIntent` (iOS 18): deja empezar a grabar el micrófono desde segundo plano, a
///   cambio de mostrar una Live Activity mientras se graba (la crea `LiveActivityController` al
///   pasar a "escuchando", dentro del mismo `perform()`). Antes iniciar abría la app
///   (`openAppWhenRun`), porque sin esto iOS no deja grabar en segundo plano.
/// - `LiveActivityIntent`: se ejecuta en la app aunque esté en segundo plano.
///
/// `nonisolated` (el proyecto aísla todo al main actor por defecto): los requisitos estáticos de
/// `AppIntent` no están aislados; solo `perform()` necesita el main actor.
/// También `LiveActivityIntent`: así iOS lo ejecuta en la app y no en la extensión de widgets.
/// Solo con `AudioRecordingIntent`, el botón del Centro de Control lo ejecutaba en la extensión
/// (sin micrófono ni sesión: no pasaba nada, 23/10/2026); Pausa y Detener, que ya eran
/// `LiveActivityIntent`, sí llegaban a la app.
nonisolated struct ToggleTranslationIntent: AudioRecordingIntent, LiveActivityIntent {
    // `static let` con literal: el extractor de metadatos de App Intents (en tiempo de
    // compilación) necesita leer el título como constante. `LocalizedStringResource` es
    // `Sendable`, así que Swift 6 lo acepta.
    static let title: LocalizedStringResource = "Iniciar o detener traducción"

    @MainActor
    func perform() async throws -> some IntentResult {
        await AppCommands.shared.send(.toggle)
        return .result()
    }
}

/// Botón del Centro de Control: abre la app (ahí se eligen los idiomas y se pulsa Iniciar).
/// Decisión del usuario (01/11/2026): con los idiomas a elegir, poner un botón por idioma no era
/// práctico, y empezar sin abrir la app no deja elegirlos. Siri, Atajos y el botón de Acción
/// siguen empezando en segundo plano (`ToggleTranslationIntent`).
nonisolated struct OpenTranslatorIntent: AppIntent {
    static let title: LocalizedStringResource = "Abrir Traductor"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        .result()
    }
}

/// Botón "Pausa" de la Live Activity: deja de escuchar sin abrir la app.
nonisolated struct PauseTranslationIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pausar traducción"

    @MainActor
    func perform() async throws -> some IntentResult {
        if !(await AppCommands.shared.send(.pause)) {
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
        if !(await AppCommands.shared.send(.stop)) {
            await TranslationActivityAttributes.endAll()
        }
        return .result()
    }
}

/// Botón "Reanudar" de la Live Activity: vuelve a escuchar sin abrir la app ni desbloquear
/// (`AudioRecordingIntent`, ver arriba).
nonisolated struct ResumeTranslationIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Reanudar traducción"

    @MainActor
    func perform() async throws -> some IntentResult {
        await AppCommands.shared.send(.resume)
        return .result()
    }
}

/// Puente entre los intents (que no tienen acceso a la pantalla) y el `SessionViewModel`: registra
/// `handler` `AppModel` al arrancar la app, también si arranca en segundo plano por un intent sin
/// llegar a crear ninguna pantalla. Si aun así llega una orden antes, se guarda y se atiende al
/// registrar el handler.
///
/// Antes `ContentView` miraba un contador con `.onChange`; con los botones de la Live Activity la
/// orden llega con la app en segundo plano, donde SwiftUI puede no redibujar, así que ahora se
/// llama directamente al handler.
@MainActor
final class AppCommands {
    enum Command: Sendable, Equatable {
        case toggle
        case pause
        case resume
        case stop
    }

    static let shared = AppCommands()

    /// Solo la última: varias seguidas antes de que exista la pantalla cuentan como una (no tiene
    /// sentido iniciar y detener en el mismo instante).
    private var pending: Command?

    /// Termina cuando la orden se ha cumplido de verdad: al iniciar, con el micrófono ya
    /// escuchando. Con la app en segundo plano, iOS la puede dormir en cuanto `perform()` acaba;
    /// si acababa antes de encender el audio, no llegaba a escuchar (Centro de Control,
    /// 23/10/2026).
    var handler: ((Command) async -> Void)? {
        didSet {
            guard let handler, let command = pending else { return }
            pending = nil
            Task { await handler(command) }
        }
    }

    /// Devuelve si había alguien para atenderla ya (si no, queda pendiente).
    @discardableResult
    func send(_ command: Command) async -> Bool {
        // En qué proceso llega: debería ser la app (com.example.traductor), no la extensión.
        print("[Traductor] Orden \(command) recibida en \(Bundle.main.bundleIdentifier ?? "?")")
        guard let handler else {
            pending = command
            return false
        }
        await handler(command)
        return true
    }
}
