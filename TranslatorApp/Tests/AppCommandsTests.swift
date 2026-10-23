import Testing
@testable import TranslatorApp

/// Las órdenes del Centro de Control, la Live Activity y los atajos (bugs del 23/10/2026: la
/// orden se perdía o llegaba a la sesión equivocada). Con una instancia propia, no la `shared`:
/// en la app de pruebas, `AppModel` ya ha registrado su handler en la compartida.
@Suite("Órdenes desde fuera de la app")
struct AppCommandsTests {
    @Test("Sin nadie que la atienda, la orden se guarda y se atiende al registrarse")
    func pendingCommandIsDeliveredOnRegistration() async {
        let commands = AppCommands()
        let delivered = await commands.send(.toggle)
        #expect(!delivered)

        var received: [AppCommands.Command] = []
        await withCheckedContinuation { continuation in
            commands.handler = { command in
                received.append(command)
                continuation.resume()
            }
        }
        #expect(received == [.toggle])
    }

    @Test("Varias antes de registrarse cuentan como la última")
    func onlyLastPendingCommandIsKept() async {
        let commands = AppCommands()
        await commands.send(.toggle)
        await commands.send(.stop)

        var received: [AppCommands.Command] = []
        await withCheckedContinuation { continuation in
            commands.handler = { command in
                received.append(command)
                continuation.resume()
            }
        }
        #expect(received == [.stop])
    }

    @Test("Con handler, send espera a que la orden termine (iOS no duerme la app a medias)")
    func sendWaitsForHandler() async {
        let commands = AppCommands()
        var finished = false
        commands.handler = { _ in
            try? await Task.sleep(for: .milliseconds(50))
            finished = true
        }
        let delivered = await commands.send(.pause)
        #expect(delivered)
        #expect(finished)
    }
}
