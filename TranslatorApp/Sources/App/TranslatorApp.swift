import SwiftUI

@main
struct TranslatorApp: App {
    init() {
        // Ya al arrancar: si arranca por un intent en segundo plano (Centro de Control, Live
        // Activity), su orden necesita la sesión aunque no haya pantalla.
        _ = AppModel.shared
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
