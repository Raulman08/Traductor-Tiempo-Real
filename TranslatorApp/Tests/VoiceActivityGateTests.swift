import AVFoundation
import Testing
@testable import TranslatorApp

/// La puerta de voz decide cuándo escucha el reconocedor y cuándo puede sonar la traducción
/// ("no hablar encima"). Se prueba con audio sintético: silencio y un tono fuerte.
@Suite("Puerta de voz")
struct VoiceActivityGateTests {
    private static let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!

    /// 1024 muestras (~21 ms), como los búferes del micrófono.
    private static func buffer(amplitude: Float) -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        buffer.frameLength = 1024
        let samples = buffer.floatChannelData![0]
        for index in 0..<1024 {
            samples[index] = amplitude * sin(Float(index) * 0.1)
        }
        return buffer
    }

    private static let silence = buffer(amplitude: 0)
    private static let voice = buffer(amplitude: 0.3)

    @Test("En silencio no oye a nadie")
    func silenceIsNotVoice() {
        let gate = VoiceActivityGate(sensitivity: .normal)
        for _ in 0..<50 { gate.process(Self.silence) }
        #expect(!gate.isSpeaking)
        #expect(!gate.heardVoice(within: .seconds(1)))
    }

    @Test("Un golpe suelto no abre la puerta; dos búferes seguidos sí")
    func needsTwoLoudBuffers() {
        let gate = VoiceActivityGate(sensitivity: .normal)
        for _ in 0..<20 { gate.process(Self.silence) }
        gate.process(Self.voice)
        #expect(!gate.isSpeaking)
        #expect(!gate.heardVoice(within: .seconds(1)))
        gate.process(Self.voice)
        #expect(gate.isSpeaking)
        #expect(gate.heardVoice(within: .seconds(1)))
    }

    @Test("Al reiniciarla olvida la voz oída (no retiene la traducción por el propio altavoz)")
    func resetForgetsVoice() {
        let gate = VoiceActivityGate(sensitivity: .normal)
        for _ in 0..<5 { gate.process(Self.voice) }
        #expect(gate.heardVoice(within: .seconds(1)))
        gate.requestReset()
        #expect(!gate.isSpeaking)
        #expect(!gate.heardVoice(within: .seconds(1)))
    }

    @Test("Hasta que el reconocedor está listo guarda el audio, y luego se lo pasa todo (con lo de antes de la voz)")
    func pendingAudioIsDeliveredWhenReady() {
        let gate = VoiceActivityGate(sensitivity: .normal)
        var delivered = 0
        gate.sink = { _ in delivered += 1 }
        for _ in 0..<10 { gate.process(Self.silence) }
        for _ in 0..<5 { gate.process(Self.voice) }
        #expect(delivered == 0)
        gate.markReady()
        gate.process(Self.voice)
        // Los 10 de silencio (pre-escucha, < 1 s) + los 5 de voz + el último.
        #expect(delivered == 16)
    }

    @Test("Con la puerta desactivada (Responder) pasa todo, también el silencio")
    func bypassDeliversEverything() {
        let gate = VoiceActivityGate(sensitivity: .normal)
        var delivered = 0
        gate.sink = { _ in delivered += 1 }
        gate.setBypass(true)
        for _ in 0..<7 { gate.process(Self.silence) }
        #expect(delivered == 7)
    }

    @Test("En el modo de dos iPhones, una voz lejana (floja) no cuenta")
    func nearVoiceOnlyIgnoresQuietVoice() {
        let gate = VoiceActivityGate(sensitivity: .nearVoiceOnly)
        let distant = Self.buffer(amplitude: 0.005)
        for _ in 0..<20 { gate.process(Self.silence) }
        for _ in 0..<10 { gate.process(distant) }
        #expect(!gate.isSpeaking)
    }
}
