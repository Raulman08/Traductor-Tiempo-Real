import AVFoundation
import Foundation

/// Translation engine that streams audio to a home server reachable over Tailscale, where
/// Whisper (ASR) → NLLB/Opus-MT (translation) → Piper/Kokoro (TTS) run on a GPU. Higher quality
/// than `OnDeviceEngine`, but depends on the server being reachable.
///
/// Stub for Fase 0 — see docs/ROADMAP.md. Fase 2 wires:
/// - `start()`: open a `URLSessionWebSocketTask` to `serverURL` and negotiate the audio format.
/// - `submit(_:)`: encode the buffer and send it over the socket.
/// - incoming messages become `.partialTranscript`, `.translatedText` and `.synthesizedAudio`
///   events; `SessionViewModel` falls back to `OnDeviceEngine` if the connection drops
///   (docs/ARCHITECTURE.md §Fallback).
@MainActor
final class HomeServerEngine: TranslationEngine {
    static let defaultServerURL = URL(string: "ws://homeserver.tailnet.ts.net:8765/translate")!

    let events: AsyncStream<TranslationEngineEvent>
    private let continuation: AsyncStream<TranslationEngineEvent>.Continuation
    private let serverURL: URL

    init(serverURL: URL = HomeServerEngine.defaultServerURL) {
        self.serverURL = serverURL
        (events, continuation) = AsyncStream.makeStream()
    }

    func start() async throws {
        // TODO(Fase 2): abrir el WebSocket por Tailscale y negociar el formato de audio.
        throw TranslationEngineError.notConfigured
    }

    func stop() async {
        // TODO(Fase 2): cerrar el WebSocket.
    }

    nonisolated func submit(_ buffer: AVAudioPCMBuffer) {
        // TODO(Fase 2): codificar el buffer y enviarlo por el socket.
    }

    deinit {
        continuation.finish()
    }
}
