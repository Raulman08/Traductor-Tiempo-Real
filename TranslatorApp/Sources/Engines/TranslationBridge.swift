import Foundation
import os

/// Bridges `OnDeviceEngine` (imperative code) with the Translation framework, which only vends a
/// live `TranslationSession` through the SwiftUI `.translationTask` modifier — see
/// docs/ENGINES.md and docs/DECISIONS.md. A hidden view in `ContentView` mounts
/// `.translationTask` for the whole app lifetime and drains `attach()`, so this bridge is the
/// only thing `OnDeviceEngine` needs to know about.
///
/// `nonisolated` + `@unchecked Sendable`: both sides of the bridge (the hidden SwiftUI view's
/// task and `OnDeviceEngine`'s translation calls) only ever touch it through
/// `AsyncStream.Continuation.yield(_:)` and `CheckedContinuation.resume(_:)`, which Apple
/// documents as safe to call from any thread — see the `nonisolated` fix on
/// `OnDeviceEngine.requestAuthorization()` for why this project doesn't trust the default
/// main-actor isolation here.
nonisolated final class TranslationBridge: @unchecked Sendable {
    struct Request: Sendable {
        let text: String
        let reply: Reply
    }

    /// Respuesta a una petición que solo se puede dar UNA vez: la da la vista oculta al
    /// traducir, o el temporizador si la traducción no llega a tiempo (lo que llegue primero).
    nonisolated final class Reply: @unchecked Sendable {
        private let continuation: OSAllocatedUnfairLock<CheckedContinuation<String, Error>?>

        init(_ continuation: CheckedContinuation<String, Error>) {
            self.continuation = OSAllocatedUnfairLock(uncheckedState: continuation)
        }

        func resume(with result: Result<String, Error>) {
            let pending = continuation.withLockUnchecked { (stored: inout CheckedContinuation<String, Error>?) -> CheckedContinuation<String, Error>? in
                defer { stored = nil }
                return stored
            }
            pending?.resume(with: result)
        }
    }

    /// Una traducción tarda décimas de segundo. Si no llega en este tiempo algo se ha atascado:
    /// mejor un aviso que dejar la app en "Traduciendo…" para siempre (bug 22/10/2026, tras
    /// pausar y reanudar).
    private static let timeout: Duration = .seconds(8)

    /// Un puente por sentido, cada uno drenado por su propia vista oculta
    /// (`TranslationSessionHost(direction:)` en `ContentView`): una `TranslationSession` solo
    /// traduce el par con el que se creó.
    private static let englishToSpanish = TranslationBridge()
    private static let spanishToEnglish = TranslationBridge()

    static func bridge(for direction: TranslationDirection) -> TranslationBridge {
        switch direction {
        case .englishToSpanish: englishToSpanish
        case .spanishToEnglish: spanishToEnglish
        }
    }

    /// Solo una vista oculta traduce: la última que se ha enganchado (`attach()`).
    ///
    /// Antes había un único flujo de peticiones y todas las vistas lo drenaban. Al abrir la app
    /// desde el Centro de Control, iOS puede crear la pantalla dos veces, y la que no se ve se
    /// quedaba con la mitad de las frases sin traducirlas: 8 s y "no se ha podido traducir"
    /// (bug 23/10/2026).
    private struct Consumer: Sendable {
        var id = 0
        var continuation: AsyncStream<Request>.Continuation?
        /// Peticiones que llegan sin ninguna vista enganchada: se le dan a la siguiente.
        var pending: [Request] = []
    }

    private let consumer = OSAllocatedUnfairLock(initialState: Consumer())

    private init() {}

    /// Called by `OnDeviceEngine` with English text; suspends until the hidden view's
    /// `TranslationSession` produces a result (or the session reports an error).
    func translate(_ text: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let reply = Reply(continuation)
            let request = Request(text: text, reply: reply)
            let target = consumer.withLock { state -> AsyncStream<Request>.Continuation? in
                if state.continuation == nil {
                    state.pending.append(request)
                }
                return state.continuation
            }
            target?.yield(request)
            Task {
                try? await Task.sleep(for: Self.timeout)
                reply.resume(with: .failure(TranslationBridgeError.timedOut))
            }
        }
    }

    /// La vista oculta se engancha al empezar su `.translationTask` y traduce lo que salga de
    /// aquí. Desengancha a la anterior: su flujo termina y su bucle acaba. Si la vista
    /// desaparece (tarea cancelada), las peticiones esperan a la siguiente.
    func attach() -> AsyncStream<Request> {
        let (stream, continuation) = AsyncStream.makeStream(of: Request.self)
        let (id, previous, pending) = consumer.withLock { state in
            state.id += 1
            let previous = state.continuation
            state.continuation = continuation
            let pending = state.pending
            state.pending = []
            return (state.id, previous, pending)
        }
        continuation.onTermination = { [consumer] _ in
            consumer.withLock { state in
                if state.id == id {
                    state.continuation = nil
                }
            }
        }
        previous?.finish()
        pending.forEach { continuation.yield($0) }
        return stream
    }
}

nonisolated enum TranslationBridgeError: LocalizedError {
    case timedOut

    var errorDescription: String? {
        "La traducción no ha respondido a tiempo. Si se repite, cierra la app y vuelve a abrirla."
    }
}
