# Motores de traducción

## Contrato: `TranslationEngine`

```swift
@MainActor
protocol TranslationEngine: AnyObject {
    func start() async throws
    func stop() async
    func submit(_ buffer: AVAudioPCMBuffer) async
    var events: AsyncStream<TranslationEngineEvent> { get }
}
```

- `start()` prepara los recursos de la sesión (modelo de reconocimiento, sesión de traducción,
  socket…) y puede fallar (`throws`) si el motor no está disponible — por ejemplo,
  `HomeServerEngine` lanzará `TranslationEngineError.notConfigured` si no puede alcanzar el
  servidor.
- `submit(_:)` recibe un buffer de audio capturado del micrófono integrado, en inglés. Se llama
  una vez por buffer, en el orden en que llegan.
- `events` es un único `AsyncStream` con todo lo que el motor va produciendo: transcripciones
  parciales y finales, texto traducido, audio ya sintetizado en español
  (`AVAudioPCMBuffer`, para que `AudioPlaybackManager` no necesite saber qué motor lo generó) y
  la latencia de cada `PipelineStage`.
- `PipelineStage` (`capture`, `speechRecognition`, `translation`, `speechSynthesis`,
  `audioOutput`) es el mismo enum para los dos motores, para que `LatencyRecorder` no distinga
  entre ellos.

El protocolo está aislado a `@MainActor` porque, en esta fase, nada en el pipeline corre todavía
fuera del hilo principal. Cuando la Fase 1 añada trabajo real de ASR/TTS que bloquee, hay que
decidir con el profiler (Instruments) qué parte necesita salir del main actor — no antes.

## `OnDeviceEngine` (Opción B, Fase 1)

Frameworks de Apple, sin red:

- **ASR:** `SFSpeechRecognizer` con `requiresOnDeviceRecognition = true` y
  `shouldReportPartialResults = true`. Las solicitudes basadas en buffer caducan a los ~1 minuto
  (ver [LIMITATIONS.md](LIMITATIONS.md)), así que `submit(_:)` tendrá que reabrir la solicitud
  periódicamente sin perder palabras a caballo entre una solicitud y la siguiente.
- **Traducción:** framework Translation. La única forma documentada de obtener una
  `TranslationSession` es el modificador SwiftUI `.translationTask` (ver
  [DECISIONS.md](DECISIONS.md)) — `OnDeviceEngine` necesitará una vista SwiftUI oculta (por
  ejemplo, montada una sola vez en `ContentView` con tamaño cero) que le entregue la sesión antes
  de poder traducir imperativamente.
- **TTS:** `AVSpeechSynthesizer` con una voz `es-ES` o `es-MX`. Calidad "default" por defecto;
  "enhanced"/"premium" requieren que el usuario las descargue a mano (ver
  [LIMITATIONS.md](LIMITATIONS.md)).

## `HomeServerEngine` (Opción A, Fase 2)

Todo el trabajo pesado corre en el servidor de casa, accesible por Tailscale:

- Transporte: `URLSessionWebSocketTask` contra `HomeServerEngine.defaultServerURL`
  (`ws://homeserver.tailnet.ts.net:8765/translate` — host de ejemplo, se sustituirá por el real
  en Fase 2).
- Servidor: Whisper en streaming (faster-whisper) → traducción (NLLB u Opus-MT) → TTS (Piper o
  Kokoro). Alternativa de una pieza a evaluar: Seamless Streaming de Meta (licencia no
  comercial, válida para una beta cerrada).
- Requiere GPU NVIDIA en el servidor, idealmente ≥ 8 GB de VRAM — sin confirmar todavía qué GPU
  tiene el servidor real del usuario (ver pendiente en [LIMITATIONS.md](LIMITATIONS.md)).

## Cómo añadir un motor nuevo

1. Crear un `final class` que implemente `TranslationEngine`, aislado a `@MainActor` igual que
   los dos existentes.
2. Usar `AsyncStream.makeStream()` para `events`, exactamente como `OnDeviceEngine` y
   `HomeServerEngine`.
3. No añadir ninguna dependencia de red/SDK de pago sin actualizar la restricción de coste cero
   en el README.
4. Cambiar `EngineConfiguration.makeCurrentEngine()` para que devuelva la instancia nueva. Nada
   más en la app debería necesitar cambios.
