import Foundation
import os

/// Bridges `OnDeviceEngine` (imperative code) with the Translation framework, which only vends a
/// live `TranslationSession` through the SwiftUI `.translationTask` modifier — see
/// docs/ENGINES.md and docs/DECISIONS.md. A hidden view in `ContentView` mounts
/// `.translationTask` for the whole app lifetime and drains `requests()`, so this bridge is the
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

    private let stream: AsyncStream<Request>
    private let streamContinuation: AsyncStream<Request>.Continuation

    private init() {
        (stream, streamContinuation) = AsyncStream.makeStream()
    }

    /// Called by `OnDeviceEngine` with English text; suspends until the hidden view's
    /// `TranslationSession` produces a result (or the session reports an error).
    func translate(_ text: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let reply = Reply(continuation)
            streamContinuation.yield(Request(text: text, reply: reply))
            Task {
                try? await Task.sleep(for: Self.timeout)
                reply.resume(with: .failure(TranslationBridgeError.timedOut))
            }
        }
    }

    /// Consumed once by the hidden view's `.translationTask` action closure, in a loop for as
    /// long as that view stays mounted.
    func requests() -> AsyncStream<Request> {
        stream
    }
}

nonisolated enum TranslationBridgeError: LocalizedError {
    case timedOut

    var errorDescription: String? {
        "La traducción no ha respondido a tiempo. Si se repite, cierra la app y vuelve a abrirla."
    }
}
