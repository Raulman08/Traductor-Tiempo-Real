# Arquitectura

## Flujo de audio

1. El **micrófono integrado** del iPhone capta a la otra persona — nunca el micrófono de los
   auriculares, que captaría la voz del usuario (`AudioSessionConfigurator`, forzado con
   `AVAudioSession`).
2. **ASR** (reconocimiento de voz) en streaming, en inglés.
3. **Traducción** en streaming, inglés → español.
4. **TTS** (síntesis de voz) en español.
5. El audio sale por los **auriculares Bluetooth** (`AudioPlaybackManager`), o por el altavoz si
   no hay ninguno conectado.

```mermaid
flowchart LR
    Mic["Micrófono integrado"] --> Capture["AudioCaptureManager"]
    Capture -- "AVAudioPCMBuffer" --> Engine["TranslationEngine\n(OnDeviceEngine u HomeServerEngine)"]
    Engine -- "ASR" --> Transcript["Texto en inglés"]
    Transcript -- "Traducción" --> Translated["Texto en español"]
    Translated -- "TTS" --> Synth["AVAudioPCMBuffer traducido"]
    Synth --> Playback["AudioPlaybackManager"]
    Playback --> Headphones["Auriculares Bluetooth"]
    Engine -. "evento de latencia por etapa" .-> Latency["LatencyRecorder"]
    Latency --> UI["ContentView"]
```

## Módulos

| Módulo | Qué hace | Cambia al cambiar de motor |
|---|---|---|
| `AudioSessionConfigurator` | Configura `AVAudioSession` (categoría, ruta de entrada forzada al mic integrado, modo background) | No |
| `AudioCaptureManager` | Captura buffers de audio con `AVAudioEngine` | No |
| `AudioPlaybackManager` | Reproduce buffers de audio traducido con `AVAudioEngine` | No |
| `TranslationEngine` (protocolo) | Contrato ASR → traducción → TTS | — |
| `OnDeviceEngine` | Implementación con frameworks de Apple, 100% en el iPhone | Sí (es una implementación) |
| `HomeServerEngine` | Implementación que delega en el servidor de casa vía Tailscale | Sí (es una implementación) |
| `EngineConfiguration` | El único punto donde se elige qué motor se instancia | — |
| `LatencyRecorder` | Guarda la duración de cada `PipelineStage` de la última sesión | No |
| `SessionViewModel` / `ContentView` | Orquesta capture + engine + playback + UI | No |

El resto de la app solo conoce el protocolo `TranslationEngine`: ni la UI ni los módulos de
audio importan `OnDeviceEngine` o `HomeServerEngine` directamente. Cambiar de motor es cambiar
la única línea de `EngineConfiguration.makeCurrentEngine()`.

## Fallback (Fase 2, todavía no implementado)

Cuando exista `HomeServerEngine` funcional, `SessionViewModel` deberá capturar el error que
lance `HomeServerEngine.start()` (o un corte de conexión a mitad de sesión) y reintentar con
`OnDeviceEngine` automáticamente, avisando en la UI de que se ha perdido la conexión con el
servidor de casa. No existe código de fallback todavía: hoy solo hay un motor activo a la vez,
elegido en `EngineConfiguration`.

## Background audio

`UIBackgroundModes = ["audio"]` en `Info.plist` permite seguir reproduciendo el audio traducido
con la pantalla bloqueada. Para que la captura también siga activa en segundo plano, la sesión
de `AVAudioSession` debe permanecer activa (`AudioSessionConfigurator.activate()`) mientras dura
la conversación.
