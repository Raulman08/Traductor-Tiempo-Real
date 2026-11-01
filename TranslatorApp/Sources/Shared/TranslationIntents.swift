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

    /// Idioma de la otra persona con el que empezar (cada botón del Centro de Control puede
    /// llevar el suyo). Vacío: el último usado (Siri, Atajos, botón de Acción).
    @Parameter(title: "Idioma")
    var language: LanguageEntity?

    init() {}

    init(language: LanguageEntity?) {
        self.language = language
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let language {
            await AppCommands.shared.send(.toggleWithLanguage(language.id))
        } else {
            await AppCommands.shared.send(.toggle)
        }
        return .result()
    }
}

/// Un idioma para elegir en un botón del Centro de Control. La extensión de widgets no tiene la
/// lista que da el iPhone (`ForeignLanguage.available()` es de la app), así que ofrece una lista
/// fija de los habituales; el identificador es el del reconocedor ("zh-CN"), como `ForeignLanguage`.
nonisolated struct LanguageEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Idioma"
    static let defaultQuery = LanguageQuery()

    let id: String

    /// "Chino (China continental)".
    var name: String {
        let name = Locale(identifier: "es-ES").localizedString(forIdentifier: id) ?? id
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "ZH".
    var shortName: String {
        (Locale(identifier: id).language.languageCode?.identifier ?? id).uppercased()
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    static let common = [
        "en-US", "en-GB", "fr-FR", "de-DE", "it-IT", "pt-PT", "pt-BR", "zh-CN", "zh-TW", "ja-JP",
        "ko-KR", "ru-RU", "ar-SA", "nl-NL", "pl-PL", "tr-TR", "uk-UA", "hi-IN", "th-TH", "vi-VN",
        "id-ID", "sv-SE", "da-DK",
    ].map(LanguageEntity.init(id:))
}

nonisolated struct LanguageQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [LanguageEntity] {
        identifiers.map(LanguageEntity.init(id:))
    }

    func suggestedEntities() async throws -> [LanguageEntity] {
        LanguageEntity.common.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Lo que se elige al añadir un botón "Traducir" al Centro de Control: su idioma. iOS no deja
/// abrir un menú al pulsar un control sin abrir la app (y entonces ya no sería en segundo plano),
/// así que se elige al añadirlo; se pueden poner varios, uno por idioma (01/11/2026).
nonisolated struct TranslationControlConfiguration: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Idioma de la conversación"

    @Parameter(title: "Idioma de la otra persona (vacío: el último usado)")
    var language: LanguageEntity?

    init() {}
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
        /// Como `toggle`, pero si empieza, con este idioma de la otra persona ("zh-CN").
        case toggleWithLanguage(String)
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
