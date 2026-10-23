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
