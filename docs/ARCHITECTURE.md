# Arquitectura

## Flujo de audio

1. El **micrófono integrado** del iPhone capta a la otra persona — nunca el micrófono de los
   auriculares, que captaría la voz del usuario (`AudioSessionConfigurator`, forzado con
   `AVAudioSession`).
2. **ASR** (reconocimiento de voz) en streaming, en inglés.
3. **Traducción** en streaming, inglés → español.
4. **TTS** (síntesis de voz) en español.
5. El audio sale por los **auriculares Bluetooth**, o por el altavoz si no hay ninguno conectado.
   Captura y reproducción comparten un único `AVAudioEngine` (`AudioEngineManager`). Sin
   auriculares, mientras suena la traducción por el altavoz se ignora el micrófono, para que el
   español no vuelva a entrar como si fuera inglés (protección contra eco por software).

```mermaid
flowchart LR
    Mic["Micrófono integrado"] --> Capture["AudioEngineManager\n(tap de entrada + protección contra eco)"]
    Capture -- "AVAudioPCMBuffer" --> Engine["TranslationEngine\n(OnDeviceEngine u HomeServerEngine)"]
    Engine -- "ASR" --> Transcript["Texto en inglés"]
    Transcript -- "Traducción" --> Translated["Texto en español"]
    Translated -- "TTS" --> Synth["AVAudioPCMBuffer traducido"]
    Synth --> Playback["AudioEngineManager\n(reproductor, mismo motor)"]
    Playback --> Headphones["Auriculares Bluetooth"]
    Engine -. "evento de latencia por etapa" .-> Latency["LatencyRecorder"]
    Latency --> UI["ContentView"]
```

## Módulos

| Módulo | Qué hace | Cambia al cambiar de motor |
|---|---|---|
| `AudioSessionConfigurator` | Configura `AVAudioSession` (categoría, ruta de entrada forzada al mic integrado, modo background) | No |
| `AudioEngineManager` | Un único `AVAudioEngine`: captura el micrófono (tap) y reproduce el audio traducido (`AVAudioPlayerNode`), sin auriculares ignora el micrófono mientras suena la traducción (eco); acelera la voz sin cambiar el tono (`AVAudioUnitTimePitch`, 1,15x-1,3x) si se acumulan más de 2 s de traducción por sonar; si iOS para el motor (`AVAudioEngineConfigurationChange`) avisa para recrearlo. Convierte a 22.050 Hz mono si una voz entrega otro formato | No |
| `TranslationEngine` (protocolo) | Contrato ASR → traducción → TTS | — |
| `OnDeviceEngine` | Implementación con frameworks de Apple, 100% en el iPhone | Sí (es una implementación) |
| `HomeServerEngine` | Implementación que delega en el servidor de casa vía Tailscale | Sí (es una implementación) |
| `EngineConfiguration` | El único punto donde se elige qué motor se instancia | — |
| `TranslationDirection` | Sentido de la traducción (inglés → español / español → inglés) y todo lo que depende del idioma: reconocedor, par de traducción, voz | — |
| `AudioInputRouter` | Decide a qué motor va cada buffer del micrófono: sesión (otra persona), respuesta del usuario o ninguno (mientras suena la respuesta) | No |
| `TranslationBridge` | Puente `AsyncStream` + `CheckedContinuation` entre `OnDeviceEngine` (imperativo) y la `TranslationSession` de SwiftUI | No (lo usa `OnDeviceEngine`; `HomeServerEngine` no lo necesita) |
| `LatencyRecorder` | Retraso percibido (fin de frase → empieza a sonar la traducción): última frase, media y peor de la sesión; más el desglose por `PipelineStage` (no se suman entre sí) | No |
| `SessionViewModel` / `ContentView` | Orquesta capture + engine + playback + UI | No |
| `ConversationExchange` | Una frase en inglés emparejada con su traducción al español (la unidad mínima tanto del historial en vivo como de una conversación guardada) | No |
| `ConversationStore` | Persiste las conversaciones guardadas en un JSON en `Documents`; guarda/renombra/elimina | No |
| `GlossaryStore` / `GlossaryView` | Glosario personal (nombres y términos en inglés) en `UserDefaults`; `OnDeviceEngine` lo pasa como `contextualStrings` en cada frase. Pantalla desde el icono del libro en la cabecera | No (lo lee `OnDeviceEngine`; un motor nuevo tendría que usarlo a su manera) |
| `ConversationAssistant` / `ConversationAssistantSection` | Resumen y preguntas sobre una conversación guardada con Apple Intelligence en el iPhone (Foundation Models, iOS 26+); el resumen se guarda en `SavedConversation.summary` | No |
| `ToggleTranslationIntent` / `TranslatorShortcuts` / `AppCommands` | Atajo "Iniciar o detener traducción" para Siri, Atajos, el botón de Acción y el Centro de Control; `AppCommands` (en `Sources/Shared/`) pasa las órdenes (también Pausa/Reanudar/Detener de la Live Activity) al `SessionViewModel` mediante el handler que registra `ContentView` | No |
| `ConversationLanguage` / `LanguagesView` / `LanguagePickerView` | Los dos idiomas de la conversación (`mine`, el del usuario; `current`, el de la otra persona; los dos a elegir desde el 01/11/2026): par de traducción, reconocedor, voz y detector de idioma salen de aquí a través de `TranslationDirection`; lista de idiomas que soporta el iPhone | No |
| `LiveActivityController` / extensión `TranslatorWidgets` | Live Activity de la conversación (pantalla de bloqueo, Dynamic Island) y botón del Centro de Control. La app crea y actualiza la Live Activity; la extensión (`Widgets/`) la dibuja. Comparten `Sources/Shared/` | No |
| `StudyStore` / `StudyView` | Aprender inglés: frases guardadas desde el chat o el historial, repaso con tarjetas y repetición espaciada (1-3-7-14-30 días), pronunciación y explicación con Apple Intelligence | No |
| `ConversationExport` / `SearchHighlight` | Búsqueda en el historial (nombre, resumen, frases) con resaltado, y exportación de una conversación a texto o PDF | No |
| `PeerLink` / `TwoPhoneSession` / `TwoPhoneView` (`Sources/TwoPhone/`) | Modo de dos iPhones: conexión directa (MultipeerConnectivity), cada iPhone reconoce y traduce a su dueño, envía el texto y el otro lo dice en voz alta; chat compartido | Usa `OnDeviceEngine` sin voz (`speaksTranslation: false`) |
| `SavedConversationsView` | Pantalla (lista nativa de iOS) para ver, renombrar y eliminar conversaciones guardadas | No |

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

`UIBackgroundModes = ["audio"]` en `Resources/Info.plist` permite seguir reproduciendo el audio traducido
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

> **21/10/2026: las tarjetas se han sustituido por una interfaz tipo chat** (toda la
> conversación, inglés arriba y español debajo de cada frase) — ver `docs/MEJORAS.md`,
> "Rediseño tipo chat". Lo de abajo describe la versión con tarjetas, guardada en la rama
> `backup/tarjetas-2026-10-21`.

`ContentView` implementa el mockup de diseño (`voice-translator-mobile-interface`,
handoff recibido como `.dc.html`): dos tarjetas, inglés arriba (fondo sutil) y español abajo
(fondo con la luminosidad OPUESTA al tema — claro sobre oscuro, oscuro sobre claro — para que la
traducción destaque como contenido protagonista). Paleta exacta (claro/oscuro) y animaciones
(anillos pulsantes dobles tras el botón, cursor parpadeante en la transcripción, puntos
"escribiendo" mientras se espera traducción, botón "Copiar") en `Palette`/`PulsingRings`/
`BlinkingCaret`/`TypingDots`, privados al final de `ContentView.swift`. El historial de hasta 5
frases anteriores (`SessionViewModel.previousExchanges`) se mantuvo — el mockup solo mostraba 1,
decisión explícita del usuario de conservar las 5 ya validadas en vez de seguir el mockup al pie
de la letra en ese punto; sin límite de líneas (antes se truncaban a medias con `lineLimit(1)`).

El icono del micrófono usa el SF Symbol `mic` en vez de copiar a mano el SVG del mockup (mismo
glifo, nativo y accesible). El marco del iPhone, la isla dinámica, la barra de estado falsa y el
indicador de inicio del mockup son maquetación de la herramienta de diseño, no de la app real —
el dispositivo ya dibuja los suyos.

### El "hueco negro" (resuelto — causa real: falta de `UILaunchScreen`)

Al pasar de texto flotando (que llenaba la pantalla con `Spacer()`, confirmado en dispositivo
real — ver `git show 9bce23b:TranslatorApp/Sources/App/ContentView.swift`) a las tarjetas del
mockup, pedirles que "llenaran todo lo disponible" se probó de varias formas — `.frame(maxHeight:
.infinity)` con padding en el orden equivocado, `ScrollView` anidado en un `VStack` flexible,
`.safeAreaInset` con frame explícito a pantalla completa — y en cada intento seguía apareciendo
una franja negra real arriba y abajo en dispositivo real. Una prueba con `body` reducido a un
`Color.red.ignoresSafeArea()` sin nada más pareció al principio confirmar que ni eso llenaba la
pantalla (esquinas redondeadas y una barra de estado fantasma, firma del selector de apps) — pero
spoiler: esa pista era un callejón sin salida.

**Actualización final (commit `240f723`):** la causa real no era de layout. El `.app` instalado no
tenía `UILaunchScreen` en su Info.plist, así que iOS lo ejecutaba en modo de compatibilidad
(pantalla de iPhone antiguo, bandas negras arriba y abajo) — por eso ningún cambio de SwiftUI lo
arreglaba. Se resolvió en `project.yml` (ver `docs/DEBUG_LOG.md`). El `VStack`+`Spacer` actual se
mantiene porque está probado en dispositivo real, pero la explicación de abajo del "hueco negro"
como bug de layout es histórica y no es la causa.

La explicación original (previa al diagnóstico final) fue doble:

1. **Build obsoleto/con caché crasheando.** El dispositivo tenía instalado un build cuyo
   `Info.plist` embebido no incluía `NSMicrophoneUsageDescription` (aunque el `Info.plist` del
   repo sí la tiene) — la app crasheaba nada más pedir permiso de micrófono, lo que explicaba que
   no respondiera al tacto. Arreglo: borrar la app del dispositivo, borrar `DerivedData`, volver
   a generar y compilar desde cero.
2. **El hueco negro, con la app ya funcionando de verdad, seguía ahí — y sí era un bug real**,
   introducido justo al rediseñar con tarjetas (confirmado: no estaba en el `VStack`+`Spacer`
   original). La solución fue volver exactamente a ese patrón original — `VStack(spacing: 0) {
   header; Spacer(minLength:); cardsArea; Spacer(minLength:); micArea }`, sin ningún
   `.frame(maxWidth:/maxHeight: .infinity)` ni `ScrollView`/`.safeAreaInset` a nivel de toda la
   pantalla — en vez de seguir intentando variantes de "que esto llene el espacio disponible",
   que nunca se comportaron como cabría esperar en este proyecto pese a ser el patrón
   recomendado por Apple. El coste: la pantalla completa ya no se desplaza si el contenido es muy
   largo — por eso `historyView` tiene su propio `ScrollView` acotado a una altura fija
   (`.frame(maxHeight: 130)`) en vez de dejar crecer toda la pantalla sin límite, y el transcript/
   traducción en vivo llevan `.lineLimit(4)` defensivo.

**Conversaciones guardadas.** Cada sesión completa (inglés+español por frase, sin el límite de 5
del historial en pantalla) se guarda sola en `ConversationStore` al pulsar "Detener"
(`SessionViewModel.stopSession()`), como JSON en `Documents` — sin SwiftData ni servidor, acorde
a "cero dependencias de pago". Se accede desde un icono en la cabecera (`SavedConversationsView`,
lista nativa de iOS, deliberadamente sin la paleta a medida del traductor en vivo) con renombrar
y eliminar por deslizar. El emparejamiento inglés↔español no se reconstruye a partir del
transcript en vivo (ya puede ir por la frase siguiente cuando llega la traducción): viaja junto
en el propio evento, `TranslationEngineEvent.translatedText(source:target:)`.

Transiciones de estado con springs críticamente amortiguados (sin rebote — no son gestos con
momentum, son respuesta de la app), botón de micrófono con feedback instantáneo al tacto y
vibración háptica, latencia escondida en un desplegable (`DisclosureGroup`) en vez de ocupar
pantalla siempre.

**Cuidado si se añade otra animación continua** (tipo el anillo pulsante mientras escucha,
`TimelineView`): tiene que crecer solo con `scaleEffect` sobre un `.frame()` fijo, nunca cambiar
el `.frame()` en cada fotograma — si lo hace, el contenedor (`ZStack`/`VStack`) se reajusta al
hijo más grande sin parar y toda la pantalla alrededor "rebota" en bucle. Ya pasó una vez — ver
`PROJECT_STATUS.md` §3.
