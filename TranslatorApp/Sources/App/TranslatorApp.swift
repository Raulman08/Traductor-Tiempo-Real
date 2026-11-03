import SwiftUI

@main
struct TranslatorApp: App {
    /// Orientaciones permitidas (vertical, salvo la cámara; ver `OrientationLock`).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    /// La app hace de anfitriona de las pruebas (Cmd+U): sin pantalla ni sesión, para que no
    /// pida el micrófono ni su vista de traducción se lleve las frases de las pruebas.
    private static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    init() {
        // Ya al arrancar: si arranca por un intent en segundo plano (Centro de Control, Live
        // Activity), su orden necesita la sesión aunque no haya pantalla.
        if !Self.isRunningTests {
            _ = AppModel.shared
        }
    }

    var body: some Scene {
        WindowGroup {
            if Self.isRunningTests {
                Text("Ejecutando pruebas…")
            } else {
                ContentView()
            }
        }
    }
}
