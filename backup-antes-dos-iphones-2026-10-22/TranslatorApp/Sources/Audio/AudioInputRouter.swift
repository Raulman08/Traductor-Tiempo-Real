import AVFoundation
import os

/// Decide a qué motor va cada buffer del micrófono: al de la sesión normal (la otra persona,
/// inglés → español), al de "Responder hablando" (el usuario, español → inglés) o a ninguno
/// (mientras suena la respuesta en inglés por el altavoz, para que no se vuelva a traducir).
///
/// Lo llama `AudioEngineManager.onBuffer` desde el hilo de audio en tiempo real y lo cambia
/// `SessionViewModel` desde el main actor, de ahí el lock. `@unchecked Sendable` y
/// `uncheckedState`: los motores no son `Sendable`, pero desde aquí solo se llama a
/// `submit(_:)`, que es `nonisolated` y seguro desde cualquier hilo (ver `TranslationEngine`).
nonisolated final class AudioInputRouter: @unchecked Sendable {
    enum Mode {
        /// Al motor de la sesión (la otra persona).
        case main
        /// Al motor de la respuesta (el usuario mantiene pulsado "Responder").
        case reply
        /// A ninguno: está sonando la respuesta por el altavoz.
        case muted
    }

    private struct State {
        var mode: Mode = .main
        var main: (any TranslationEngine)?
        var reply: (any TranslationEngine)?
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    func setMainEngine(_ engine: (any TranslationEngine)?) {
        state.withLockUnchecked { $0.main = engine }
    }

    func setReplyEngine(_ engine: (any TranslationEngine)?) {
        state.withLockUnchecked { $0.reply = engine }
    }

    func setMode(_ mode: Mode) {
        state.withLockUnchecked { $0.mode = mode }
    }

    /// Hilo de audio en tiempo real.
    func route(_ buffer: AVAudioPCMBuffer) {
        let target = state.withLockUnchecked { state -> (any TranslationEngine)? in
            switch state.mode {
            case .main: state.main
            case .reply: state.reply
            case .muted: nil
            }
        }
        target?.submit(buffer)
    }
}
