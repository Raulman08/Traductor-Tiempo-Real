# Estado del proyecto — Traductor en tiempo real

Última actualización: 23/10/2026. **El seguimiento detallado, paso a paso, está en
[docs/MEJORAS.md](docs/MEJORAS.md)** (al final, "Estado al cierre del 23/10/2026"). Ver `git log`
para el detalle commit a commit.

## 0. Novedades del 23/10/2026 — rama `speechanalyzer` pasada a `main`, probado en el iPhone

- **Motor nuevo `SpeechAnalyzerEngine`** (iOS 26, la API del Traducir de Apple): reconocimiento
  continuo, más rápido. Retraso medio ~1,2 s (peor caso ~2,8 s en frases propias en español).
  Volver al motor antiguo: `EngineConfiguration.preferSpeechAnalyzer = false` (una línea), o la
  rama `backup/antes-speechanalyzer-2026-10-23`.
- **Detectar idioma** (menú lateral): reconoce inglés y español a la vez, sin pulsar Responder;
  lo dicho en español suena en inglés por el altavoz. Falla con algún préstamo ("okay perfect" →
  "okey perfecto").
- **No hablar encima:** sin auriculares (y con lo propio en Detectar idioma), la voz de la
  traducción espera a 1 s de silencio; el texto sale igual de rápido.
- **Pantalla de bloqueo y Dynamic Island** (Live Activity): estado, tiempo, última frase y
  Pausa/Reanudar/Detener sin desbloquear.
- **Centro de Control / pantalla de bloqueo:** botón "Traducir" que **empieza sin abrir la app**
  (`AudioRecordingIntent`; en iOS 26 traduce sin pantalla).
- "Detalles técnicos" mide los dos idiomas y la espera a que se deje de hablar.

**Siguientes proyectos (orden decidido el 03/11/2026):** al terminar la app del iPhone, la **app de
Android**, y después la **app de Mac para traducir llamadas de Discord**. Ver docs/ROADMAP.md.

Pendiente: "okay perfect" en Detectar idioma, primera frase lenta (~2,6 s), voz más lenta con
el iPhone bloqueado, primera palabra perdida a veces (todo pendiente de la consola de la app).

## 0b. Estado al 22/10/2026 — todo probado en dispositivo real

Además de lo de la Fase 1 (sección 1, más abajo, que queda como historia):

- **Chat** con toda la conversación (lo dicho en pequeño, la traducción en grande; lo propio a
  la derecha). Menú lateral (⋯ o deslizar desde el borde derecho) con Conversaciones guardadas,
  Repaso, Dos iPhones y Glosario.
- **Responder hablando** (mantener, hablar español, soltar → inglés alto por el altavoz, también
  con auriculares). Un solo reconocedor activo a la vez (el de la otra persona se suspende).
- **Pausa** sin terminar la conversación; **editar frases** a mano (en vivo y en el historial,
  con volver a traducir).
- **Conversaciones guardadas:** buscar (con resaltado), exportar a texto o PDF, seleccionar y
  borrar varias, renombrar; **resumen y preguntas con Apple Intelligence**.
- **Aprender inglés:** guardar frases enteras, una parte o palabras escritas a mano; repaso
  **hablado** (el iPhone comprueba lo que dices), repetición espaciada, pronunciación normal y
  lenta, explicación con IA (con la frase de contexto).
- **Glosario personal** (acierto parcial: "Raul" a veces sale "Rahul").
- **Modo de dos iPhones** (MultipeerConnectivity, sin internet): cada uno habla en su idioma y
  oye al otro traducido en su iPhone; "Mantener para hablar" por defecto; chat compartido; cada
  uno guarda la conversación ("Con <persona> · fecha").
- **Rendimiento:** frases cortadas por puntuación (retraso medio ~0,6-0,75 s), precalentamiento
  de traducción y voz, audio y reconocedor fuera del hilo principal, animaciones sin redibujar
  cada fotograma, chat en vista aparte, guardado en disco en segundo plano. Energía: "High"
  (zona baja); siguiente paso propuesto: puerta de voz (ver MEJORAS.md).
- Funciona con **cualquier auricular o sin auriculares** (a diferencia de la traducción en
  directo de Apple, que exige AirPods compatibles).

Sin confirmar todavía (ver MEJORAS.md): ajuste de 400 ms, ritmo adaptativo en monólogos, atajo
del botón de Acción/Siri, palabras dudosas, recuperación tras llamadas.

## 1. Resumen del estado (Fase 1, histórico)

**Fase 0 (esqueleto) y Fase 1 (Opción B: motor 100% en el iPhone) están funcionalmente
completas y probadas en dispositivo real.** Fase 2 (servidor en casa) y Fase 3 (clonación de
voz) no han empezado.

Lo que funciona hoy, de punta a punta, en un iPhone real con auriculares:

- Captura de audio del micrófono integrado (nunca el de los auriculares) vía `AVAudioEngine`.
- Reconocimiento de voz en inglés en streaming, on-device (`SFSpeechRecognizer`).
- Segmentación por pausas de silencio (~900 ms): cada frase se trata como una unidad cerrada en
  vez de releer el texto acumulado desde el principio en cada actualización parcial.
- Traducción inglés → español con el framework Translation de Apple, vía una vista SwiftUI
  oculta (`TranslationSessionHost`) que es la única forma documentada de obtener una
  `TranslationSession`.
- Síntesis de voz en español (`AVSpeechSynthesizer`), seleccionando automáticamente la voz de
  mejor calidad instalada en el dispositivo (default/enhanced/premium).
- Reproducción del audio traducido por los auriculares Bluetooth o el altavoz.
- Medición de latencia real por etapa (captura, pausa de silencio, traducción, síntesis,
  reproducción), visible en pantalla.
- Frases en cola sin cancelar: si llega una frase nueva antes de que la anterior termine de
  traducirse/sintetizarse, se encolan en orden (ya no se descarta la anterior — se probó y hacía
  que se perdieran frases enteras sin avisar).
- Errores de traducción/síntesis visibles en pantalla (aviso no bloqueante), sin interrumpir la
  sesión, filtrando el ruido esperado ("no speech detected" al reiniciar el reconocimiento).
- Indicador de "Traduciendo…" mientras se espera la respuesta.
- Captura, reproducción y motor se recrean de cero en cada sesión (parar → iniciar), tras
  confirmar que reutilizar `AVAudioEngine`/`SFSpeechRecognizer` entre sesiones era poco fiable.
- Permiso de micrófono pedido en cuanto se abre la pantalla (no al pulsar "Iniciar"), con aviso
  explícito si se deniega — evita que la primera sesión falle en silencio por una carrera con el
  permiso de reconocimiento de voz, que sí se esperaba explícitamente.

- Interfaz rediseñada aplicando las guías de diseño de Apple (traducción como contenido
  protagonista, botón circular con feedback háptico e instantáneo al tacto, estado como píldora
  con material translúcido, latencia escondida en un desplegable).
- Historial de las últimas 5 traducciones de la sesión, visible en texto pequeño debajo de la
  traducción actual.
- `AudioSessionConfigurator.deactivate()` libera el micrófono/altavoz al parar una sesión.
- Accesibilidad básica: el botón de micrófono (antes solo un icono) tiene
  `accessibilityLabel`/`accessibilityHint` para VoiceOver.

- Botón para limpiar la pantalla al terminar una conversación (icono de goma en la cabecera,
  solo con la sesión parada; no borra lo guardado). Probado en dispositivo real.
- Glosario personal (ahora en el menú lateral): palabras y nombres que el reconocedor debe
  preferir. Probado en dispositivo real (acierto parcial) — ver `docs/MEJORAS.md` §4.
- Resumen y preguntas sobre conversaciones guardadas con Apple Intelligence (en el iPhone, sin
  red). Probado en dispositivo real — ver `docs/MEJORAS.md` §7.
- Aprender inglés (ahora en el menú lateral): frases guardadas desde el chat o el historial,
  repaso hablado y repetición espaciada, pronunciación y explicación con IA. Probado — ver
  `docs/MEJORAS.md` §12.
- Conversaciones guardadas: cada sesión se guarda al pulsar "Detener" (`ConversationStore`, JSON
  en `Documents`) y se consulta/renombra/elimina desde `SavedConversationsView`.
- Recuperación del audio tras llamadas o cambio de auriculares (`recoverPipeline()`; pendiente
  de probar en real, ver `docs/ARCHITECTURE.md`).

**Arreglo del Info.plist (ronda 4, verificado en dispositivo real):** la app crasheaba al pedir
el micrófono y se veía con bandas negras arriba/abajo. Eran el mismo fallo: el `.app` salía con
un Info.plist mínimo (sin `NSMicrophoneUsageDescription` ni `UILaunchScreen`, y con
`UIDeviceFamily [1,2]`). Arreglo en `project.yml`: `TARGETED_DEVICE_FAMILY: "1"` a nivel de
target (el preset de XcodeGen pisaba el del proyecto) y `GENERATE_INFOPLIST_FILE: YES` con
`INFOPLIST_KEY_*` más `INFOPLIST_FILE`, que Xcode fusiona. Los permisos/claves nuevos van en los
dos sitios. Historia completa en `docs/DEBUG_LOG.md`.

**Repositorio en GitHub:** `https://github.com/Raulman08/Traductor-Tiempo-Real` — en
el Mac, clonar una vez y luego `git pull` en vez de copiar archivos a mano.

Lo que **no** está hecho: traducción verdaderamente simultánea (se traduce por frase, segmentada
por pausas de ~700 ms — ver docs/LIMITATIONS.md §Traducción por frase), `HomeServerEngine` (Fase
2, sigue siendo un stub que lanza `notConfigured`), más idiomas de entrada, clonación de voz,
distribución vía TestFlight, micrófono direccional (se evaluó y se aparcó explícitamente a
petición del usuario — ver docs/LIMITATIONS.md §Micrófono).

## 2. Arquitectura y stack

- **Plataforma:** iOS 18+, Swift 6, SwiftUI. Proyecto generado con XcodeGen
  (`TranslatorApp/project.yml`), sin `.xcodeproj` versionado — se escribe desde un servidor Linux
  y se compila en un Mac.
- **Concurrencia:** `SWIFT_DEFAULT_ACTOR_ISOLATION: MainActor` a nivel de proyecto — todo aísla a
  `@MainActor` por defecto salvo que se marque `nonisolated` explícitamente. Esto mordió varias
  veces durante el desarrollo (ver §3).
- **Módulos principales** (sin cambios desde `docs/ARCHITECTURE.md`, sigue siendo la fuente de
  verdad para el diagrama de flujo de audio):
  - `AudioSessionConfigurator` / `AudioEngineManager` (captura + reproducción en un solo motor) — capa de audio,
    agnóstica al motor de traducción.
  - `TranslationEngine` (protocolo) — contrato ASR → traducción → TTS. `submit(_:)` es
    `nonisolated` a propósito (se llama desde el hilo de audio en tiempo real).
  - `OnDeviceEngine` — implementación Fase 1 (SFSpeechRecognizer + Translation + AVSpeechSynthesizer).
  - `TranslationBridge` — puente entre `OnDeviceEngine` (código imperativo) y la
    `TranslationSession` de SwiftUI, vía un singleton + `AsyncStream` de peticiones.
  - `HomeServerEngine` — stub sin implementar (Fase 2).
  - `EngineConfiguration` — único punto donde se elige el motor activo.
  - `SessionViewModel` / `ContentView` — orquestación y UI.
- **Sin backend propio todavía.** El "servidor de casa" (Tailscale + GPU) es Fase 2, no
  implementado.
- **Sin suite de tests.** No hay target de pruebas en `project.yml`; toda la validación hasta
  ahora ha sido manual, en el dispositivo físico del usuario.

## 3. Deuda técnica y puntos frágiles

- **Sin tests automatizados.** Sería buen candidato: `LatencyRecorder`, `TranslationEngineError.message`,
  y la lógica de segmentación por pausas (hoy vive inline en `OnDeviceEngine`, no está extraída a
  una función pura fácil de testear).
- **`nonisolated(unsafe)` repetido en varios sitios** (`AudioEngineManager`,
  `OnDeviceEngine.request`/`.continuation`/`.synthesizer`/`.bestSpanishVoice`). Es necesario y
  correcto dado el aislamiento por defecto del proyecto, pero es fácil de romper: cualquiera que
  edite estas clases sin conocer el motivo puede reintroducir los crashes de aislamiento de actor
  que costó varias rondas de depuración resolver esta sesión. Mereció la pena dejar comentarios
  explicando el porqué en cada sitio — mantenerlos si se toca este código.
- **`TranslationBridge` es un singleton estático** acoplado a una vista oculta montada una vez en
  `ContentView`. Funciona porque solo hay una pantalla y una sesión activa a la vez; si el
  proyecto crece a múltiples pantallas o sesiones concurrentes, este diseño no escala tal cual.
- **`SFSpeechRecognizer`/`AVAudioEngine`/`AVAudioSession` se recrean de cero en cada sesión**
  (parar → iniciar) por fiabilidad — confirmado con pruebas reales, no solo sospecha. Es un
  workaround a un comportamiento no documentado de Apple, no una garantía formal.
- **Segmentación por pausa de silencio (~700 ms) es una heurística simple**, no traducción
  simultánea real. No maneja correcciones del reconocimiento de voz (si ASR revisa palabras
  anteriores a mitad de frase). Cortar también por longitud se probó y se descartó por empeorar
  la calidad de traducción notablemente. Documentado como límite consciente de la Fase 1, no un bug.
- **`HomeServerEngine` no tiene implementación real** — lanza `notConfigured` siempre. Sin
  fallback automático motor-a-motor todavía (anotado como pendiente en `docs/ARCHITECTURE.md`).
- **Fricciones operativas de la cuenta Apple gratuita:** cada redeploy pide confiar de nuevo el
  perfil de desarrollador, y caduca cada 7 días. No es un bug de código, pero afecta al ciclo de
  prueba.
- **Energy Impact "High"** observado puntualmente en Xcode durante pruebas; no perfilado a fondo
  con Instruments todavía.
- **Info.plist duplicado a propósito** (`Resources/Info.plist` + `INFOPLIST_KEY_*` en
  `project.yml`): si se edita solo uno, puede volver el crash o las bandas negras. Mantener
  ambos sincronizados.
- **Lección de diagnóstico:** el "hueco negro" se persiguió durante horas como bug de SwiftUI y
  era configuración de build (falta de `UILaunchScreen`). Ante síntomas de pantalla/arranque,
  inspeccionar primero el Info.plist del `.app` instalado (`plutil -p`).
- **Lección de SwiftUI (rediseño visual):** una animación continua (`TimelineView`, el anillo
  pulsante del botón mientras escucha) que cambia su `.frame()` en cada fotograma hace que el
  `ZStack` contenedor se reajuste al hijo más grande sin parar, y toda la pantalla "rebota" en
  bucle. Arreglo: tamaño de layout fijo + `scaleEffect` (puramente visual, no participa en
  layout) para cualquier animación de tamaño continua. Si se añade otra animación "viva" (no
  disparada por un cambio de estado puntual), revisar esto primero.
- **Historial de conversación limitado a la sesión actual** (últimas 5, en memoria) — no
  persiste entre sesiones ni se puede exportar/compartir. Suficiente para repasar lo dicho hace
  un momento, no para guardar una conversación completa.
