import ActivityKit
import Foundation

/// La Live Activity de la conversación en curso (pantalla de bloqueo y Dynamic Island): se crea al
/// empezar a escuchar, cambia con la pausa y con cada frase traducida, y se quita al terminar.
/// La dibuja la extensión de widgets (`TranslationLiveActivity`).
///
/// Solo se actualiza con frases ya traducidas, no con cada palabra reconocida: cada
/// actualización despierta la pantalla de bloqueo, y gastaría batería para nada.
@MainActor
final class LiveActivityController {
    /// Tope de cada texto: los datos de una Live Activity no pueden pasar de 4 KB.
    private static let maxCharacters = 300

    private var activity: Activity<TranslationActivityAttributes>?
    private var content = TranslationActivityAttributes.ContentState(
        status: .listening,
        original: "",
        translation: "",
        isMine: false
    )
    /// Las actualizaciones son asíncronas: se encadenan para que no lleguen desordenadas.
    private var lastUpdate: Task<Void, Never>?

    /// Sigue el estado de la sesión: escuchando → la crea (o la pone en marcha si estaba en
    /// pausa), en pausa → la marca, parada o con error → la quita.
    func sessionStateChanged(to state: SessionState) {
        switch state {
        case .listening:
            if activity == nil {
                start()
            } else {
                content.status = .listening
                push()
            }
        case .paused:
            content.status = .paused
            push()
        case .idle, .error:
            end()
        }
    }

    func show(original: String, translation: String, isMine: Bool) {
        content.original = String(original.prefix(Self.maxCharacters))
        content.translation = String(translation.prefix(Self.maxCharacters))
        content.isMine = isMine
        push()
    }

    private func start() {
        content = .init(status: .listening, original: "", translation: "", isMine: false)
        // Solo se puede crear con la app en primer plano: Iniciar, Responder o un atajo que la
        // abre. Si el usuario las ha desactivado (Ajustes → Traductor), no se hace nada.
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            activity = try Activity.request(
                attributes: TranslationActivityAttributes(startedAt: .now),
                content: ActivityContent(state: content, staleDate: nil)
            )
        } catch {
            print("[Traductor] Live Activity: no se pudo crear (\(error.localizedDescription))")
        }
    }

    private func push() {
        guard let activity else { return }
        let content = ActivityContent(state: self.content, staleDate: nil)
        let previous = lastUpdate
        lastUpdate = Task {
            await previous?.value
            await activity.update(content)
        }
    }

    private func end() {
        guard let activity else { return }
        self.activity = nil
        let content = ActivityContent(state: self.content, staleDate: nil)
        let previous = lastUpdate
        lastUpdate = Task {
            await previous?.value
            await activity.end(content, dismissalPolicy: .immediate)
        }
    }
}
