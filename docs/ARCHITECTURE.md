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
| `TranslationBridge` | Puente `AsyncStream` + `CheckedContinuation` entre `OnDeviceEngine` (imperativo) y la `TranslationSession` de SwiftUI | No (lo usa `OnDeviceEngine`; `HomeServerEngine` no lo necesita) |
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
con la pantalla bloqueada o la app en segundo plano (sin cerrarla). Para que la captura también
siga activa en segundo plano, la sesión de `AVAudioSession` debe permanecer activa
(`AudioSessionConfigurator.activate()`) mientras dura la conversación. Al parar la sesión,
`AudioSessionConfigurator.deactivate()` libera el micrófono/altavoz para otras apps — la sesión
de audio solo está activa mientras se está escuchando, no de forma continua entre usos de la app.

Esto no cubre cerrar la app del todo (deslizarla en el selector) ni apagar el iPhone — iOS no
permite seguir ejecutando código en ninguno de los dos casos, para ninguna app.

### Recuperación tras interrupción o cambio de ruta

Una sesión larga en segundo plano puede verse interrumpida por una llamada, Siri, u otra app que
tome el audio (`AVAudioSession.interruptionNotification`), o por conectar/desconectar los
auriculares Bluetooth a mitad de conversación (`AVAudioSession.routeChangeNotification`). Sin
gestionarlo, el motor de captura/reproducción se queda colgado en silencio y la sesión no se
recupera sola al volver.

`SessionViewModel` escucha ambas notificaciones (`observeAudioSessionNotifications()`) mientras
hay una sesión activa y, si el sistema avisa de que se puede reanudar (interrupción) o el cambio
de ruta es relevante (`.oldDeviceUnavailable`/`.newDeviceAvailable`), llama a
`recoverPipeline()`: recrea motor, captura y reproducción desde cero (misma solución que ya usa
el resto del proyecto para `AVAudioEngine`/`SFSpeechRecognizer` poco fiables tras un cambio de
estado) sin tocar `state` ni el transcript/historial — para el usuario la conversación sigue
siendo la misma, solo se reconecta el audio por debajo.

**No confirmado en dispositivo real todavía** (a diferencia del resto de la Fase 1, que sí lo
está): falta probar una sesión larga en segundo plano con una llamada entrante real y con
conectar/desconectar los auriculares a mitad de conversación.

## Interfaz

`ContentView` implementa el mockup de diseño (`voice-translator-mobile-interface`,
handoff recibido como `.dc.html`): dos tarjetas, inglés arriba (fondo sutil) y español abajo
(fondo con la luminosidad OPUESTA al tema — claro sobre oscuro, oscuro sobre claro — para que la
traducción destaque como contenido protagonista). Paleta exacta (claro/oscuro) y animaciones
(anillos pulsantes dobles tras el botón, cursor parpadeante en la transcripción, puntos
"escribiendo" mientras se espera traducción, botón "Copiar") en `Palette`/`PulsingRings`/
`BlinkingCaret`/`TypingDots`, privados al final de `ContentView.swift`. El historial de hasta 5
traducciones anteriores (`SessionViewModel.history`) se mantuvo — el mockup solo mostraba 1,
decisión explícita del usuario de conservar las 5 ya validadas en vez de seguir el mockup al pie
de la letra en ese punto.

El icono del micrófono usa el SF Symbol `mic` en vez de copiar a mano el SVG del mockup (mismo
glifo, nativo y accesible). El marco del iPhone, la isla dinámica, la barra de estado falsa y el
indicador de inicio del mockup son maquetación de la herramienta de diseño, no de la app real —
el dispositivo ya dibuja los suyos.

Transiciones de estado con springs críticamente amortiguados (sin rebote — no son gestos con
momentum, son respuesta de la app), botón de micrófono con feedback instantáneo al tacto y
vibración háptica, latencia escondida en un desplegable (`DisclosureGroup`) en vez de ocupar
pantalla siempre.

**Cuidado si se añade otra animación continua** (tipo el anillo pulsante mientras escucha,
`TimelineView`): tiene que crecer solo con `scaleEffect` sobre un `.frame()` fijo, nunca cambiar
el `.frame()` en cada fotograma — si lo hace, el contenedor (`ZStack`/`VStack`) se reajusta al
hijo más grande sin parar y toda la pantalla alrededor "rebota" en bucle. Ya pasó una vez — ver
`PROJECT_STATUS.md` §3.
