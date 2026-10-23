import Testing
@testable import TranslatorApp

/// Con dos pantallas, las dos vistas de traducción se repartían las frases y la mitad tardaba
/// 8 s y fallaba (bug 23/10/2026). Solo debe traducir la última que se engancha.
///
/// `.serialized`: los puentes son globales (uno por sentido), no pueden usarse a la vez.
@Suite("Puente de traducción", .serialized)
struct TranslationBridgeTests {
    @Test("Solo traduce la última vista enganchada; la anterior deja de recibir")
    func latestConsumerWins() async throws {
        let bridge = TranslationBridge.bridge(for: .englishToSpanish)
        let old = bridge.attach()
        let new = bridge.attach()

        // La vista antigua: su flujo tiene que terminar (si no, se quedaría frases).
        let oldFinished = Task {
            var received = 0
            for await request in old {
                received += 1
                request.reply.resume(with: .success("vieja"))
            }
            return received
        }
        // La nueva contesta a todo.
        let newConsumer = Task {
            for await request in new {
                request.reply.resume(with: .success("[\(request.text)]"))
            }
        }

        let first = try await bridge.translate("one")
        let second = try await bridge.translate("two")
        #expect(first == "[one]")
        #expect(second == "[two]")
        #expect(await oldFinished.value == 0)

        newConsumer.cancel()
    }
}
