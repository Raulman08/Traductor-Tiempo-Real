import Foundation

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
        let continuation: CheckedContinuation<String, Error>
    }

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
            streamContinuation.yield(Request(text: text, continuation: continuation))
        }
    }

    /// Consumed once by the hidden view's `.translationTask` action closure, in a loop for as
    /// long as that view stays mounted.
    func requests() -> AsyncStream<Request> {
        stream
    }
}
