# Roadmap

| Fase | Qué incluye | Estado |
|---|---|---|
| **0 — Esqueleto y documentación** | Proyecto Xcode (vía XcodeGen), protocolo `TranslationEngine`, stubs de `OnDeviceEngine` y `HomeServerEngine`, captura/reproducción de audio reales, pantalla mínima, métricas de latencia (estructura lista, sin datos reales todavía), toda la documentación de `docs/` | **Hecho (2026-10-14)** |
| **1 — Opción B** | `OnDeviceEngine` funcionando de extremo a extremo con voz genérica (`SFSpeechRecognizer` + Translation framework + `AVSpeechSynthesizer`); medir latencia real por etapa; resolver la dependencia de `OnDeviceEngine` con una vista SwiftUI oculta (ver [ENGINES.md](ENGINES.md)) | **Hecho (2026-10-19)** — probado en dispositivo real con auriculares. Pendiente de esta fase, movido a mejoras futuras: traducción realmente simultánea (hoy se traduce por frase, segmentada por pausas — ver [LIMITATIONS.md](LIMITATIONS.md)), historial de conversación, selector de idioma de entrada |
| **2 — Opción A** | Servidor en casa + Tailscale + `HomeServerEngine` real (WebSocket, Whisper/NLLB o Seamless Streaming, Piper/Kokoro); comparar latencia y calidad con la Fase 1; implementar el fallback automático a `OnDeviceEngine` descrito en [ARCHITECTURE.md](ARCHITECTURE.md) | Pendiente — bloqueado por especificaciones del servidor (ver [LIMITATIONS.md](LIMITATIONS.md)) |
| **3 — Clonación de voz** | Sustituir el TTS de `HomeServerEngine` por uno con clonación (Seamless Expressive en servidor propio, o ElevenLabs si se abandona la restricción de coste cero); capturar los primeros segundos de voz de cada interlocutor | Pendiente |
| **4 — Beta con terceros** | TestFlight (cuenta de desarrollador), texto de consentimiento para el interlocutor, política de privacidad | Pendiente |

Este archivo se actualiza al cerrar cada fase, no solo al final del proyecto.
