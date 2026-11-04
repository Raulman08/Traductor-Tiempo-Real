# Roadmap

| Fase | Qué incluye | Estado |
|---|---|---|
| **0 — Esqueleto y documentación** | Proyecto Xcode (vía XcodeGen), protocolo `TranslationEngine`, stubs de `OnDeviceEngine` y `HomeServerEngine`, captura/reproducción de audio reales, pantalla mínima, métricas de latencia (estructura lista, sin datos reales todavía), toda la documentación de `docs/` | **Hecho (2026-10-14)** |
| **1 — Opción B** | `OnDeviceEngine` funcionando de extremo a extremo con voz genérica (`SFSpeechRecognizer` + Translation framework + `AVSpeechSynthesizer`); medir latencia real por etapa; resolver la dependencia de `OnDeviceEngine` con una vista SwiftUI oculta (ver [ENGINES.md](ENGINES.md)) | **Hecho (2026-10-19)** — probado en dispositivo real con auriculares. Pendiente de esta fase, movido a mejoras futuras: traducción realmente simultánea (hoy se traduce por frase, segmentada por pausas — ver [LIMITATIONS.md](LIMITATIONS.md)), historial de conversación, selector de idioma de entrada |
| **2 — Opción A** | Servidor en casa + Tailscale + `HomeServerEngine` real (WebSocket, Whisper/NLLB o Seamless Streaming, Piper/Kokoro); comparar latencia y calidad con la Fase 1; implementar el fallback automático a `OnDeviceEngine` descrito en [ARCHITECTURE.md](ARCHITECTURE.md) | Pendiente — bloqueado por especificaciones del servidor (ver [LIMITATIONS.md](LIMITATIONS.md)) |
| **3 — Clonación de voz** | Sustituir el TTS de `HomeServerEngine` por uno con clonación (Seamless Expressive en servidor propio, o ElevenLabs si se abandona la restricción de coste cero); capturar los primeros segundos de voz de cada interlocutor | Pendiente |
| **Futuro — Modo conversación entre dos iPhones** | Idea del usuario (21/10/2026): dos iPhones con la app conectados entre sí. El iPhone A capta español por su micro y la traducción al inglés suena en el iPhone B; el B capta inglés y el español suena en el A. Los dos ven el mismo chat y cada uno puede guardar la conversación en su dispositivo, como ahora. Implica: traducción en los dos sentidos (español → inglés además de inglés → español), conexión entre iPhones (candidatos gratuitos: MultipeerConnectivity o Nearby Interaction, sin servidor) y chat con mensajes de dos hablantes. La interfaz tipo chat (MEJORAS.md) ya está pensada para esto | **Prototipo hecho y probado con dos iPhones (22/10/2026)** — ver MEJORAS.md. Para usarlo con alguien de fuera de casa hace falta la Fase 4 (distribución) |
| **4 — Beta con terceros** | TestFlight (cuenta de desarrollador), texto de consentimiento para el interlocutor, política de privacidad | Pendiente |

Este archivo se actualiza al cerrar cada fase, no solo al final del proyecto.

## Más idiomas (cuando la app esté terminada) — decidido 23/10/2026

El usuario quiere añadir más idiomas una vez terminada la app. **Tenerlo en cuenta en todo lo que
se toque desde ya:** no meter más supuestos "inglés ⇄ español" en código nuevo.

Dónde está hoy el par fijo (lo que habrá que generalizar):
- `TranslationDirection` (enum de dos casos `englishToSpanish`/`spanishToEnglish`): idioma del
  reconocedor, par del framework Translation, voz. → Pasará a un par `(origen, destino)` de un
  tipo `Language`; el usuario elige su idioma y el de la otra persona.
- `TranslationBridge` / `TranslationSessionHost`: una sesión de traducción por sentido.
- Textos de la interfaz que nombran los idiomas ("Habla en español…", "Responder en inglés").
- Repaso / aprender inglés (`StudyStore`, `StudyPractice`): pensado para inglés.
- Dos iPhones: cada iPhone manda su sentido (`PeerMessage.speakerDirection`).

Lo que ya está preparado: `SpeechAnalyzerEngine` admite N reconocedores (`directions`, un `Lane`
por idioma); "Detectar idioma" es elegir el más seguro entre ellos, así que con más idiomas basta
con añadir lanes (con 3 o más, más CPU: limitar a los idiomas de la conversación).

> **Más idiomas: hecho el 23-24/10/2026** (el de la otra persona a elegir, Repaso por idiomas,
> descarga desde la app). Ver docs/MEJORAS.md.

## Traducir llamadas en tiempo real — app de Mac (después de Android; decidido 25/10/2026, orden 03/11/2026)

> **Decisión del usuario (25/10/2026):** en cuanto la app del iPhone esté terminada, el siguiente
> proyecto es la **app de Mac para traducir llamadas de Discord** (sección de abajo). Las llamadas
> del iPhone no se pueden hacer con una app propia (ver abajo).

**Qué quiere el usuario:** durante una llamada, oír a la otra persona traducida y que ella le oiga
a él traducido, en tiempo real. En llamadas del iPhone y en Discord desde el Mac.

### Llamadas del iPhone (teléfono, WhatsApp, FaceTime…): no se puede con una app propia

iOS no deja a ninguna app de terceros oír el audio de una llamada ni meter audio en ella
(privacidad): ni del teléfono ni de otra app. Solo una app de VoIP propia (CallKit) controla el
audio de **sus** llamadas, no las de otras.

**Alternativa que ya existe:** iOS 26 trae **Traducción en directo** de Apple en Teléfono,
FaceTime y Mensajes (Ajustes → Apps → Teléfono → Traducción en directo), con Apple Intelligence:
traduce en los dos sentidos durante la llamada, para un número limitado de idiomas.

### Discord (o cualquier app de llamadas) en el Mac: sí se puede

Sería **una app para macOS** (aparte, reaprovechando el motor de esta: `SpeechAnalyzer`,
Translation y la voz existen en macOS 26):

1. **Oír a la otra persona:** capturar el audio de Discord (taps de audio de Core Audio por
   proceso, macOS 14.4+, o ScreenCaptureKit) → reconocer → traducir → texto en pantalla y/o voz
   en los auriculares.
2. **Que te oigan traducido:** un **micrófono virtual** (p. ej. BlackHole, gratis y de código
   abierto, o un driver propio `AudioServerPlugIn`): la app escucha tu micrófono real, traduce, y
   la voz traducida va al micrófono virtual, que se elige como micrófono en Discord.
3. Retraso esperable ~1-2 s por frase, como en el iPhone; la otra persona oye una voz sintética.

**Coste:** 0 € (todo en el Mac; BlackHole gratis). Firmar la app con la cuenta gratuita sirve
para uso propio. **Esfuerzo:** proyecto nuevo grande (app de Mac + audio virtual). **Cuándo:** justo
después de terminar la app del iPhone (decidido). Antes de empezar: decidir con el usuario si es
repo aparte o un objetivo macOS en este mismo proyecto (compartiendo `Engines/`), y si la voz
traducida se oye en sus auriculares además del texto.

## App para Android (decidido 03/11/2026: en cuanto la app de Apple esté terminada)

**Decisión del usuario:** cuando la app del iPhone esté terminada, se hace la de Android, **antes
que la app de Mac** para Discord (confirmado 03/11/2026: Android duplica el mercado para venderla).
Orden: iPhone → Android → Mac.

**Cómo:** reescribir en **Kotlin + Jetpack Compose** (el código Swift no sirve: usa piezas que
solo existen en Apple). Se reaprovecha lo aprendido: `docs/MEJORAS.md` es la especificación
(cada función, cada fallo y su arreglo).

| iPhone | Android (todo en el móvil, gratis) |
|---|---|
| `SpeechAnalyzer` / `SFSpeechRecognizer` | `SpeechRecognizer` sin conexión (Android 13+) o Whisper |
| Translation (Apple) | Google **ML Kit Translation** (~60 idiomas, sin conexión) |
| `AVSpeechSynthesizer` | `TextToSpeech` |
| `NLLanguageRecognizer` (Detectar idioma) | ML Kit Language ID |
| Live Activity | Notificación de servicio en primer plano con botones |
| Control del Centro de Control / atajos | Botón de ajustes rápidos (Quick Settings tile) |
| MultipeerConnectivity (dos iPhones) | Google Nearby Connections (Android ↔ Android) |
| Apple Intelligence (Repaso, resumen) | Gemini Nano (solo móviles recientes); en el resto, IA en la nube (de pago) |

**Ojo:** iPhone ↔ Android en el modo "dos móviles" no sale con la conexión directa de cada uno:
haría falta servidor o un protocolo propio por wifi.

**Costes:** arranque 25 $ (Google Play, una vez) + un Android de pruebas si no hay (~150-200 € de
segunda mano; el emulador no sirve para el micro). Recurrentes 0 € (todo en el móvil). Google se
queda un 15 % (primer millón).

## Tagalo en el iPhone (plan revisado el 04/11/2026; se empieza cuando la cámara esté probada)

**Decisión del usuario:** primero compilar y probar lo pendiente de la cámara; si va bien, añadir
tagalo sobre una base que se sabe que funciona.

**Comprobado (04/11/2026):**
- Apple no lo tiene en Traducir: iOS 27 añade 9 idiomas y tagalo no está (lista de la beta; falta
  comprobar en un iPhone la del framework Translation y `SpeechTranscriber.supportedLocales`). Texto
  en vivo sí parece leer filipino.
- ML Kit Translation incluye tagalo (`tl`), ~30 MB por idioma, 30-150 MB de memoria en uso.
- ML Kit solo se ofrece oficialmente por **CocoaPods** (`pod 'GoogleMLKit/Translate'`): cambia el
  flujo de trabajo (`pod install`, abrir `.xcworkspace`, encajarlo con XcodeGen). El envoltorio SPM
  (d-date/google-mlkit-swiftpm) no es oficial y avisa de rechazos en App Store Connect con alguna
  versión.
- ML Kit parece no incluir arm64 para simulador (fuentes antiguas, confirmar): Cmd+U probablemente
  solo en el iPhone.
- WhisperKit: paquete SPM, licencia MIT. La página solo da el tamaño del modelo mayor (626 MB).

**Sin verificar:** calidad de Whisper en tagalo y su retraso en el iPhone; condiciones comerciales
de ML Kit (leerlas antes de vender); tamaños de los modelos pequeños de Whisper.

**Alcance de la 1ª versión:**
- Conversación: Whisper por frase (no en directo, más retraso) + ML Kit. Lo dicho al tagalo, **solo
  en texto** (sin voz comercial gratuita: Meta MMS no es comercial; Google Cloud TTS cuesta por uso
  y pide internet).
- Sin "Detectar idioma" ni Repaso hablado en tagalo; guardar frases y leerlas sí. Cámara: si
  `NLLanguageRecognizer` detecta bien el tagalo.
- En la app: alternativas por etapa (reconocer, traducir, hablar); la lista de idiomas suma Apple +
  extra, marcando "sin voz" y "descarga grande".

**Negocio:** nicho de la comunidad filipina en el extranjero (también en España). Validar gratis
antes de construirlo (preguntar en sus grupos).
