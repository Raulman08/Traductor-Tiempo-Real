import ActivityKit

/// La sesión de traducción y los datos guardados, uno solo para toda la app.
///
/// Antes los creaba `ContentView.init()`, y cada pantalla tenía los suyos. Al abrir la app desde
/// el botón del Centro de Control, iOS puede crear la pantalla dos veces: la primera atendía
/// "iniciar" y se quedaba traduciendo (se oía), y la que se ve estaba vacía, sin ningún texto
/// (bug 23/10/2026). Ahora todas las pantallas muestran la misma sesión.
@MainActor
final class AppModel {
    static let shared = AppModel()

    let conversationStore: ConversationStore
    let viewModel: SessionViewModel
    let glossaryStore = GlossaryStore()
    let studyStore = StudyStore()

    private init() {
        // `viewModel` necesita el mismo `conversationStore` para poder guardar la sesión al parar.
        let store = ConversationStore()
        conversationStore = store
        viewModel = SessionViewModel(conversationStore: store)
        // Órdenes de los atajos, el Centro de Control y la Live Activity. Aquí y no en la
        // pantalla: iniciar desde el Centro de Control arranca la app en segundo plano, y puede
        // que no llegue a crearse ninguna pantalla.
        AppCommands.shared.handler = { [viewModel] command in
            await viewModel.perform(command)
        }
        // Una Live Activity que quedó de una sesión cerrada de golpe ya no sirve. Solo las que
        // había al arrancar (la lista se toma ya): una que cree esta sesión no se toca.
        let leftovers = Activity<TranslationActivityAttributes>.activities
        Task {
            for activity in leftovers {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
