# Registro de decisiones

Formato: contexto → decisión → alternativas descartadas. Las decisiones técnicas verificadas
contra documentación de Apple incluyen sus fuentes.

## Alcance y producto (decididas antes de este repo)

- **Plataforma: solo iOS para la beta.** Contexto: validar el flujo rápido con un único Mac/iPhone
  disponible. Alternativas descartadas: Android en paralelo (duplica trabajo sin validar nada
  nuevo todavía).
- **Un solo sentido de traducción** (inglés hablado → español escuchado). Contexto: el caso de
  uso real es entender a alguien que habla inglés, no mantener una conversación bidireccional.
  Alternativas descartadas: traducción bidireccional (añade UI y lógica de turnos sin necesidad
  probada).
- **Voz genérica en la beta, sin clonación.** Contexto: la clonación de voz solo es viable en un
  servidor propio (ver más abajo) y añade complejidad de captura de timbre y aspectos legales.
  Se aplaza a la Fase 3.
- **Coste cero: nada de APIs de pago en la nube.** Contexto: validar el producto antes de asumir
  coste recurrente. Alternativas descartadas: Google/Azure Translate, ElevenLabs TTS — quedan
  anotadas como opción futura si se abandona esta restricción.
- **Motor intercambiable detrás de una interfaz común** (`TranslationEngine`). Contexto: el motor
  en el dispositivo (Opción B) y el motor en servidor propio (Opción A) tienen calidad y
  dependencias muy distintas; no se quiere reescribir captura/reproducción/UI al cambiar de uno
  a otro. Ver [ENGINES.md](ENGINES.md).

## Decisiones técnicas verificadas en esta fase (2026-10-14)

### Destino mínimo: iOS 18.0

El framework Translation de Apple (necesario para traducir sin coste y sin conexión) solo
expone una `TranslationSession` a través del modificador SwiftUI `.translationTask`, introducido
en iOS 18 / Xcode 16 (WWDC24, sesión "Meet the Translation API"). No se encontró un inicializador
puramente imperativo (fuera de SwiftUI) en la documentación ni en el material de WWDC revisado.
**Consecuencia de arquitectura:** `OnDeviceEngine` necesitará montar una vista SwiftUI oculta
para obtener la sesión antes de poder traducir de forma imperativa — anotado en
[ENGINES.md](ENGINES.md) como trabajo de Fase 1.

Alternativa descartada: apuntar a iOS 17.4 (primera versión con `TranslationSession` accesible
desde Swift) — se descarta porque el modificador `.translationTask` que de hecho vende la sesión
no está documentado como disponible hasta iOS 18.

Pendiente de reverificar en Fase 1: si una versión de iOS posterior a esta investigación añadió
una vía imperativa (el informe original ya avisaba de esto). Confirmar contra la documentación
de Apple vigente en ese momento, no asumir que esta nota sigue siendo cierta.

Fuentes:
- [Meet the Translation API — WWDC24 (Apple Developer)](https://developer.apple.com/videos/play/wwdc2024/10117/)
- [Translation/TranslationSession API in Swift (WWDC 2024)](https://medium.com/@omairahmedkhan/translation-translationsession-api-in-swift-wwdc-2024-cddc4d8c2eb5)
- [iOS 18 — Apple's Translation API](https://medium.com/aviv-product-tech-blog/ios-18-apples-translation-api-ea9a5afc281f)

### SFSpeechRecognizer: partial results sí, pero con límites

`SFSpeechRecognizer` sí soporta resultados parciales en streaming
(`shouldReportPartialResults = true` en el `SFSpeechRecognitionRequest`), lo necesario para no
esperar a que la persona termine de hablar. `requiresOnDeviceRecognition = true` fuerza
reconocimiento local (necesario para la restricción de coste cero y para funcionar sin
conexión), pero exige que el modelo del idioma esté descargado en el dispositivo — no está
garantizado inmediatamente tras instalar la app. Las solicitudes basadas en buffer
(`SFSpeechAudioBufferRecognitionRequest`, que es la que usaremos) tienen un límite de sesión de
~1 minuto. **Consecuencia de arquitectura:** `OnDeviceEngine` tendrá que cerrar y reabrir la
solicitud de reconocimiento periódicamente durante una conversación larga — anotado en
[LIMITATIONS.md](LIMITATIONS.md) y [ENGINES.md](ENGINES.md).

Fuentes:
- [Recognizing Speech Locally on an iOS Device Using the Speech Framework](https://www.andyibanez.com/posts/speech-recognition-sfspeechrecognizer/)
- [iOS On-Device Speech Recognition](https://medium.com/better-programming/ios-speech-recognition-on-device-e9a54a4468b5)
- [Apple's New Speech Framework: SpeechAnalyzer vs SFSpeechRecognizer](https://blakecrosley.com/blog/speech-framework-vs-sfspeechrecognizer)

### AVSpeechSynthesizer: hay voz en español por defecto, pero es básica

iOS incluye voces en español de calidad "default" sin descarga adicional (p. ej. `es-MX`,
"Paulina"). Las voces "enhanced" y "premium" —más naturales— pesan más de 100 MB cada una y el
usuario tiene que descargarlas manualmente desde Ajustes > Accesibilidad > Live Speech > Voces;
la app no puede forzar esa descarga. **Consecuencia:** la beta sonará con voz robótica salvo que
se documente al usuario cómo descargar una voz enhanced/premium — anotado en
[LIMITATIONS.md](LIMITATIONS.md).

Fuente:
- [Query AVSpeechSynthesisVoice for Quality>1 and Downloaded=True (Apple Developer Forums)](https://developer.apple.com/forums/thread/748464)

### Generación del proyecto Xcode: XcodeGen, no un `.xcodeproj` a mano

Contexto: este repositorio se mantiene desde un servidor Linux (sin Xcode); el `.xcodeproj` solo
se genera y se abre en el Mac del usuario. Decisión: describir el proyecto en
`TranslatorApp/project.yml` (XcodeGen) y no versionar el `.xcodeproj` generado, en vez de
construir el XML del `.xcodeproj` a mano. Motivo: un `.xcodeproj` hecho a mano sin Xcode es
frágil y propenso a quedar corrupto o desincronizado con los ficheros reales; XcodeGen regenera
un proyecto limpio y reproducible a partir de una fuente de texto legible y versionable.
Alternativa descartada: Tuist (más potente pero más pensado para proyectos multi-módulo grandes;
XcodeGen es suficiente para un solo target).
