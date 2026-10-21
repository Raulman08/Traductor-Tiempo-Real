# Motores de traducción

## Contrato: `TranslationEngine`

```swift
@MainActor
protocol TranslationEngine: AnyObject {
    func start() async throws
    func stop() async
    nonisolated func submit(_ buffer: AVAudioPCMBuffer)
    var events: AsyncStream<TranslationEngineEvent> { get }
}
```

- `start()` prepara los recursos de la sesión (modelo de reconocimiento, sesión de traducción,
  socket…) y puede fallar (`throws`) si el motor no está disponible — por ejemplo,
  `HomeServerEngine` lanzará `TranslationEngineError.notConfigured` si no puede alcanzar el
  servidor.
- `submit(_:)` recibe un buffer de audio capturado del micrófono integrado, en inglés.
  **`nonisolated` a propósito:** se llama directamente desde el hilo de audio en tiempo real de
  `AudioEngineManager` (ver su doc comment), nunca desde el main actor. Conformar este método
  requiere que el "sumidero" del buffer sea seguro desde cualquier hilo — ver más abajo cómo lo
  resuelve `OnDeviceEngine`.
- `events` es un único `AsyncStream` con todo lo que el motor va produciendo: transcripciones
  parciales y finales, texto traducido, audio ya sintetizado en español
  (`AVAudioPCMBuffer`, para que `AudioEngineManager` no necesite saber qué motor lo generó) y
  la latencia de cada `PipelineStage`. **El primer buffer de audio de cada frase lleva
  `phraseEndedAt`** (cuándo terminó de hablar la persona): todo motor nuevo tiene que mandarlo,
  o la app no podrá medir el retraso percibido (fin de frase → empieza a sonar la traducción).
- `PipelineStage` (`capture`, `speechRecognition`, `translation`, `speechSynthesis`,
  `audioOutput`) es el mismo enum para los dos motores, para que `LatencyRecorder` no distinga
  entre ellos. `audioOutput` no lo manda el motor: lo mide `SessionViewModel` con el callback
  de `AudioEngineManager.enqueue(_:onStartedPlaying:)`.

## Aislamiento de actor: la lección de la Fase 1

El proyecto fija `SWIFT_DEFAULT_ACTOR_ISOLATION: MainActor` (`project.yml`): todo aísla al main
actor por defecto salvo que se marque `nonisolated` explícitamente. Esto causó varios crashes
reales durante la Fase 1 (`_dispatch_assert_queue_fail` / `_swift_task_checkIsolatedSwift`) cada
vez que un callback de un framework de Apple que se invoca desde un hilo propio (no el main
actor) intentaba tocar código que había heredado el aislamiento por defecto sin que nadie lo
hubiera pedido explícitamente. Pasó con:

- El tap de `AVAudioEngine` en `AudioEngineManager` (antes `AudioCaptureManager`) (hilo de audio en tiempo real).
- El `completionHandler` de `SFSpeechRecognizer.requestAuthorization` (hilo de TCC).
- El `toBufferCallback` de `AVSpeechSynthesizer.write(_:toBufferCallback:)` (hilo propio de
  AVSpeechSynthesis).

**Patrón de arreglo, consistente en los tres casos:** marcar `nonisolated` el método o la
propiedad que ese callback externo toca, y cuando hace falta guardar estado mutable accedido
desde ese contexto no aislado (p. ej. `OnDeviceEngine.request`, `.continuation`, `.synthesizer`),
usar `nonisolated(unsafe)` — apoyándose en que la API de Apple en cuestión (`append(_:)` de
`SFSpeechAudioBufferRecognitionRequest`, `AsyncStream.Continuation.yield(_:)`) está documentada
como segura desde cualquier hilo. El compilador no puede verificarlo por sí solo; por eso
`nonisolated(unsafe)`, no `nonisolated` a secas, en esos casos.

**Al añadir un motor nuevo o tocar estos archivos:** si se quita alguno de estos `nonisolated`
sin saber por qué está ahí, los crashes vuelven. Mantener los comentarios junto a cada uno.

## `OnDeviceEngine` (Opción B, Fase 1 — hecho)

Frameworks de Apple, sin red, probado en dispositivo real:

- **ASR:** `SFSpeechRecognizer` con `requiresOnDeviceRecognition = true` y
  `shouldReportPartialResults = true`. Se recrea una instancia nueva en cada `start()` (ver
  [LIMITATIONS.md](LIMITATIONS.md) — reutilizar la misma era poco fiable). Las solicitudes
  basadas en buffer caducan a los ~1 minuto; `scheduleRenewal()` las reabre periódicamente, y
  también se reabren en cada `commitSegment()`.
- **Segmentación:** el reconocimiento en streaming reenvía el texto acumulado completo en cada
  actualización parcial, no solo la palabra nueva. `scheduleSegmentCommit()` espera una pausa de
  ~700 ms sin palabras nuevas antes de tratar lo acumulado como una frase cerrada (traducir +
  sintetizar + reiniciar el reconocimiento). Cortar por longitud en vez de por pausa se probó y
  se descartó — ver [LIMITATIONS.md](LIMITATIONS.md) §Traducción por frase.
- **Traducción:** framework Translation, vía `TranslationBridge` — un puente
  `AsyncStream<Request>` + `CheckedContinuation` entre `OnDeviceEngine` (código imperativo) y una
  vista SwiftUI oculta (`TranslationSessionHost`, montada una vez en `ContentView`) que es la
  única forma documentada de obtener una `TranslationSession` (modificador `.translationTask`).
  Requiere `@preconcurrency import Translation` para evitar errores de Sendable bajo concurrencia
  estricta.
- **TTS:** `AVSpeechSynthesizer.write(_:toBufferCallback:)` (no `.speak(_:)` — así se obtiene un
  `AVAudioPCMBuffer` para reproducirlo por `AudioEngineManager` en vez de que el sistema lo
  reproduzca directamente). La voz se elige automáticamente entre las instaladas en español,
  quedándose con la de mayor `.quality` disponible (`bestSpanishVoice`).
- **Frases que se cruzan:** no se cancela la frase anterior si llega una nueva antes de que
  termine de traducirse/sintetizarse — se dejan en cola (tanto `TranslationBridge` como
  `AVSpeechSynthesizer` procesan/hablan una detrás de otra en el orden en que llegan). Se probó
  cancelar la anterior para "no acumular retraso" y se descartó: hacía que se perdieran frases
  enteras sin avisar cuando se hablaba sin pausas largas.

## `SpeechAnalyzerEngine` (iOS 26+, paso 6 de MEJORAS.md)

Mismo enfoque que `OnDeviceEngine` (todo en el iPhone, sin coste) y misma salida
(`SpanishSpeechOutput`: Translation + `AVSpeechSynthesizer`), pero el reconocimiento usa
`SpeechAnalyzer` + `SpeechTranscriber`:

- Un único flujo continuo por sesión (`AsyncStream<AnalyzerInput>`), sin límite de ~1 minuto ni
  reinicios tras cada frase.
- El audio del micrófono se convierte en `submit(_:)` al formato que pide el analizador
  (`bestAvailableAudioFormat`, normalmente 16 kHz mono), siempre a un buffer nuevo (el del tap se
  reutiliza en cuanto vuelve el callback).
- Resultados provisionales (`volatileResults`) para mostrar en pantalla; solo se traduce texto
  definitivo (`isFinal`), y la frase se cierra con la misma `PhrasePause` que el otro motor
  cuando no queda nada provisional.
- El modelo de inglés se descarga la primera vez (`AssetInventory`), con un aviso en pantalla.
- **Pendiente:** el glosario (`contextualStrings`) no se aplica todavía en este motor.

Se elige con `EngineConfiguration.preferSpeechAnalyzer`. **Desactivado (`false`)** desde el
21/10/2026: en el iPhone iba lento y bloqueó la app — ver MEJORAS.md §6.

## `HomeServerEngine` (Opción A, Fase 2 — sin empezar)

Todo el trabajo pesado corre en el servidor de casa, accesible por Tailscale:

- Transporte: `URLSessionWebSocketTask` contra `HomeServerEngine.defaultServerURL`
  (`ws://homeserver.tailnet.ts.net:8765/translate` — host de ejemplo, se sustituirá por el real
  en Fase 2).
- Servidor: Whisper en streaming (faster-whisper) → traducción (NLLB u Opus-MT) → TTS (Piper o
  Kokoro). Alternativa de una pieza a evaluar: Seamless Streaming de Meta (licencia no
  comercial, válida para una beta cerrada) — candidato natural para resolver la traducción
  realmente simultánea que `OnDeviceEngine` no puede ofrecer sin perder calidad.
- Requiere GPU NVIDIA en el servidor, idealmente ≥ 8 GB de VRAM — sin confirmar todavía qué GPU
  tiene el servidor real del usuario (ver pendiente en [LIMITATIONS.md](LIMITATIONS.md)).
- Sigue siendo un stub: `start()` lanza `TranslationEngineError.notConfigured` siempre.

## Cómo añadir un motor nuevo

1. Crear un `final class` que implemente `TranslationEngine`, aislado a `@MainActor` igual que
   los dos existentes.
2. `submit(_:)` tiene que ser `nonisolated` (lo exige el protocolo) — si necesita guardar el
   buffer en una propiedad mutable, marcarla `nonisolated(unsafe)` y documentar por qué es segura
   (ver §Aislamiento de actor arriba).
3. Usar `AsyncStream.makeStream()` para `events`, exactamente como `OnDeviceEngine` y
   `HomeServerEngine`.
4. No añadir ninguna dependencia de red/SDK de pago sin actualizar la restricción de coste cero
   en el README.
5. Cambiar `EngineConfiguration.makeCurrentEngine()` para que devuelva la instancia nueva. Nada
   más en la app debería necesitar cambios.
