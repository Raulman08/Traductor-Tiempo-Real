import Foundation
import os
@preconcurrency import Translation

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
    private static let otherToMine = TranslationBridge(direction: .otherToMine)
    private static let mineToOther = TranslationBridge(direction: .mineToOther)

    static func bridge(for direction: TranslationDirection) -> TranslationBridge {
        switch direction {
        case .otherToMine: otherToMine
        case .mineToOther: mineToOther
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
    private let direction: TranslationDirection
    /// `TranslationSession` propia (iOS 26), para traducir sin ninguna pantalla, con el idioma de
    /// la otra persona para el que se creó (si cambia, se crea otra). `AnyObject` porque el tipo
    /// no existe en iOS 18 y no puede ir en una propiedad.
    private let directSession = OSAllocatedUnfairLock<(language: String, session: AnyObject)?>(uncheckedState: nil)

    private init(direction: TranslationDirection) {
        self.direction = direction
    }

    /// Called by `OnDeviceEngine` with English text; suspends until the hidden view's
    /// `TranslationSession` produces a result (or the session reports an error).
    ///
    /// Sin ninguna vista enganchada (la app se ha iniciado en segundo plano desde el Centro de
    /// Control o la Live Activity, sin pantalla), en iOS 26 traduce directamente con su propia
    /// sesión. En iOS 18 eso no existe: la frase espera a que se abra la app.
    func translate(_ text: String) async throws -> String {
        if direction.sourceLanguage.isExternal || direction.targetLanguage.isExternal {
            return try await ExternalTranslation.shared.translate(
                text,
                from: direction.sourceLanguage,
                to: direction.targetLanguage
            )
        }
        if #available(iOS 26.0, *), consumer.withLock({ $0.continuation == nil }) {
            return try await translateDirectly(text)
        }
        return try await withCheckedThrowingContinuation { continuation in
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

    /// Traduce con el idioma de la otra persona que se diga, no necesariamente el elegido ahora:
    /// una frase de una conversación guardada en otro idioma (al corregirla), o el Repaso, que es
    /// en inglés aunque se esté conversando en chino. Si coincide con el elegido, por el puente
    /// de siempre; si no, con una sesión propia (iOS 26; en iOS 18 no se puede).
    /// `@concurrent`: fuera del hilo principal (ver `translateDirectly`).
    @concurrent
    /// `language`: el de la otra persona (o el que se aprende); `mine`: el del usuario (o el del
    /// significado, en el Repaso).
    static func translate(
        _ text: String,
        direction: TranslationDirection,
        language: ConversationLanguage,
        mine: ConversationLanguage = .mine
    ) async throws -> String {
        if language.isExternal || mine.isExternal {
            return try await ExternalTranslation.shared.translate(
                text,
                from: direction == .otherToMine ? language : mine,
                to: direction == .otherToMine ? mine : language
            )
        }
        if language.translationLanguage == ConversationLanguage.current.translationLanguage,
           mine.translationLanguage == ConversationLanguage.mine.translationLanguage {
            return try await bridge(for: direction).translate(text)
        }
        guard #available(iOS 26.0, *) else { throw TranslationBridgeError.otherLanguage(language.name) }
        let (source, target) = direction == .otherToMine
            ? (language.translationLanguage, mine.translationLanguage)
            : (mine.translationLanguage, language.translationLanguage)
        let session = TranslationSession(installedSource: source, target: target)
        return try await session.translate(text).targetText
    }

    /// Al iniciar la conversación (iOS 26): se crea la sesión y se traduce una frase de prueba,
    /// para que la primera de verdad no cargue el modelo (la 1ª frase tardaba bastante más).
    /// Nunca saca avisos: si el idioma no está descargado, falla en silencio.
    static func prewarm() {
        guard #available(iOS 26.0, *) else { return }
        for direction in TranslationDirection.allCases
        where !direction.sourceLanguage.isExternal && !direction.targetLanguage.isExternal {
            let target = Self.bridge(for: direction)
            Task.detached(priority: .utility) {
                _ = try? await target.translateDirectly(direction.translationWarmUpText)
            }
        }
    }

    /// `@concurrent` y la sesión creada FUERA del bloqueo: antes se creaba dentro, en el hilo de
    /// quien traducía (el principal); si iOS necesitaba ese hilo para crearla, se quedaba
    /// esperando para siempre. Sospechoso de que la app se colgara (26/10/2026). Si dos llegan a
    /// la vez, se crean dos y se queda la última: no pasa nada.
    @available(iOS 26.0, *)
    @concurrent
    private func translateDirectly(_ text: String) async throws -> String {
        let language = ConversationLanguage.current.identifier
        let existing = directSession.withLockUnchecked { stored -> TranslationSession? in
            guard let stored, stored.language == language else { return nil }
            return stored.session as? TranslationSession
        }
        let session: TranslationSession
        if let existing {
            session = existing
        } else {
            print("[Traductor] Traducción sin pantalla (\(direction.rawValue), \(language))")
            session = TranslationSession(
                installedSource: direction.translationSource,
                target: direction.translationTarget
            )
            directSession.withLockUnchecked { $0 = (language, session) }
        }
        return try await session.translate(text).targetText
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
    case otherLanguage(String)

    var errorDescription: String? {
        switch self {
        case .timedOut:
            String(localized: "La traducción no ha respondido a tiempo. Si se repite, cierra la app y vuelve a abrirla.")
        case .otherLanguage(let name):
            String(localized: "Para traducir del \(name), elígelo como idioma de la otra persona.")
        }
    }
}
