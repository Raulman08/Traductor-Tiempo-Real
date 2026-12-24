# Traductor — real-time speech translator for iPhone

An iOS app that listens to the person in front of you through the iPhone microphone,
transcribes what they say, translates it and speaks the translation through your headphones
(or the speaker) while they keep talking. Speech recognition, translation and speech synthesis
run on the device, with no account or API keys (see [Privacy](#privacy) for the exceptions).

> Status: personal project, under active development. It works on real devices, but expect
> rough edges. See [docs/ROADMAP.md](docs/ROADMAP.md).

## Features

- **Live conversation translation**: speech recognition → translation → speech synthesis,
  segmented by sentence, with per-stage latency measurements.
- **Any headphones or none**: Bluetooth of any brand, wired, or the built-in speaker (it waits
  for a pause so it does not talk over people).
- **Automatic language detection** between the two conversation languages, so you can answer
  without pressing anything.
- **Free choice of languages**: both your language and the other person's are selectable among
  the ones supported by Apple's frameworks; Tagalog is added through Whisper (WhisperKit) and
  Google ML Kit.
- **Chat view of the whole conversation**: edit sentences, reply by speaking or typing, save and
  export conversations.
- **Personal glossary** to fix names and words the recognizer gets wrong.
- **On-device summaries and questions** about the conversation with Apple Intelligence (when
  available).
- **Study mode**: save sentences and practise pronouncing them.
- **Camera translation**: live text overlay or a frozen photo, detecting each text's language.
- **Two-iPhone mode**: two nearby phones connect directly (MultipeerConnectivity, no internet)
  and each one hears the other side in its own language.
- **Lock screen and Dynamic Island** (Live Activity), a **Control Center** button and
  **Shortcuts/Siri** actions.
- Interface localized (follows the system language).

## Requirements

- A Mac with **Xcode 26** or later (the project uses the iOS 26 SDK and Swift 6 strict
  concurrency).
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) and [CocoaPods](https://cocoapods.org):
  `brew install xcodegen cocoapods`. The `.xcodeproj` is not versioned; it is generated from
  `TranslatorApp/project.yml`.
- An iPhone with **iOS 18** or later (iOS 26 recommended: it enables the faster
  `SpeechAnalyzer` recognizer).
- A free Apple ID is enough to install on your own iPhone (the app expires after 7 days).
- No API keys or paid services are needed.

## Build and run

```bash
git clone https://github.com/Raulman08/Traductor-Tiempo-Real.git
cd Traductor-Tiempo-Real

# Local signing settings (git-ignored): set your own bundle identifier and, optionally, Team ID.
cp TranslatorApp/Config/Local.example.xcconfig TranslatorApp/Config/Local.xcconfig

cd TranslatorApp
xcodegen generate      # also runs `pod install`
open TranslatorApp.xcworkspace
```

In Xcode select your iPhone, choose your **Team** under *Signing & Capabilities* for the
`TranslatorApp` and `TranslatorWidgets` targets (unless you set `DEVELOPMENT_TEAM` in
`Local.xcconfig`) and press Run. Without `Local.xcconfig` the bundle identifier defaults to
`com.example.traductor`. Step-by-step guide (in Spanish): [docs/SETUP.md](docs/SETUP.md).

Unit tests (Swift Testing): `Cmd+U`, preferably with an iOS 26 simulator.

## Privacy

- Audio, transcripts and translations are processed on the device with Apple's Speech,
  Translation and Foundation Models frameworks (Tagalog: WhisperKit and ML Kit). Nothing is sent
  to a server operated by this project.
- Exceptions:
  - Google's ML Kit (Tagalog translation) sends usage and performance metrics to Google, not the
    text.
  - In Study mode, pronunciation practice and dictation send the audio to Apple's servers if the
    language has no on-device recognition.
- Language resources are downloaded over the network: speech and translation languages from
  Apple, the Whisper model (Tagalog recognition) from Hugging Face and translation models from
  Google (ML Kit).
- Two-iPhone mode sends the recognized and translated sentences to the other phone over a direct,
  encrypted connection.
- Saved conversations and study cards are stored in the app's `Documents` folder, which is not
  excluded from the device's iCloud or computer backups.
- The repository contains no personal data, credentials or keys. Personal signing settings go
  in `TranslatorApp/Config/Local.xcconfig`, which is git-ignored.

## License

Released under the [MIT License](LICENSE). You are free to use, modify and distribute it.

---

## Technical overview

How the app works inside, checked against the source code. Sizes, thresholds and timings are the
real values in the code.

Basic terms: **ASR** (automatic speech recognition) turns audio into text, **TTS** (text to
speech) turns text into audio, and an **engine** here is one object that runs the whole
ASR → translation → TTS chain.

### Technologies

| Technology | Used for | Why |
|---|---|---|
| Swift 6 (strict concurrency), SwiftUI | App and interface | Compiler-checked thread safety |
| `SpeechAnalyzer` / `SpeechTranscriber` (iOS 26) | Main speech recognizer | One continuous session that separates provisional from final text |
| `SFSpeechRecognizer` | Recognizer on iOS 18, and Study mode | Available before iOS 26 |
| Apple Translation | Text translation | On-device and free |
| `AVSpeechSynthesizer`, `AVAudioEngine` | TTS, capture and playback | TTS is written to buffers, so the app controls playback |
| Accelerate | Microphone volume measurement | Very cheap |
| WhisperKit, Google ML Kit | Tagalog recognition and translation | Apple does not offer Tagalog |
| `NaturalLanguage` | Language detection, word splitting | On-device |
| Foundation Models (iOS 26) | Summaries, questions, explanations | Apple's on-device language model |
| VisionKit, Vision | Camera translation | Live text and photo OCR (reading text in images) |
| MultipeerConnectivity | Two-iPhone mode | No internet or server |
| ActivityKit, App Intents, WidgetKit | Live Activity, Siri, Control Center | Control from outside the app |
| XcodeGen, CocoaPods | Project generation, ML Kit | The project is edited from Linux; ML Kit ships as a pod |

### Architecture

```mermaid
flowchart LR
    Mic[Built-in mic] --> Audio[AudioEngineManager]
    Audio --> Gate[VoiceActivityGate]
    Gate --> Router[AudioInputRouter]
    Router --> Engine[TranslationEngine]
    Engine -- events --> VM[SessionViewModel]
    VM --> UI[SwiftUI chat and Live Activity]
    VM -- translated voice --> Audio
    Audio --> Out[Headphones or speaker]
```

`TranslationEngine` is a protocol (a contract): `start`, `stop`, `submit(audio)` and a stream of
events (partial text, translation, synthesized audio, latency, errors).
`EngineConfiguration.makeEngine` picks the implementation:

| Engine | When it is used |
|---|---|
| `WhisperEngine` | The spoken language is one Apple lacks (Tagalog) |
| `SpeechAnalyzerEngine` | iOS 26 or later |
| `OnDeviceEngine` | iOS 18 |
| `HomeServerEngine` | Never: an unfinished stub for a future self-hosted server |

### Main flow

1. **Start** activates the audio session and forces the built-in microphone, so headphones do not
   capture your own voice.
2. A single `AVAudioEngine` records in blocks of 1024 samples.
3. The voice gate only lets audio through when someone is speaking.
4. The engine shows provisional text while the person talks.
5. After a short pause it closes the sentence, translates it and synthesizes the voice.
6. The view model adds the pair to the chat, updates the Live Activity and plays the audio.
7. **Stop** saves the whole conversation.

**Reply** (hold a button) suspends the main recognizer, routes the microphone to a second engine
in the opposite direction and forces the loudspeaker. After release the microphone is muted until
the reply has finished playing, with a 20 s safety limit.

### Algorithms and techniques

**Voice activity gate** (`Audio/VoiceActivityGate.swift`). Saves battery during silences.

- Measures each block's volume (RMS, the average signal energy) in decibels.
- Learns the background noise with a moving average (97 % old value, 3 % new).
- Speech means 12 dB above the noise and above -55 dB, for two blocks in a row.
- After 4 s of silence the recognizer is suspended.
- It keeps 1 s of earlier audio, so the start of a sentence is not lost.
- Two-iPhone mode is stricter (18 dB, -38 dB) to pick up only the nearby voice.

**Sentence segmentation** (`pauseBeforeCommit`, `Engines/OnDeviceEngine.swift`). Decides when to
translate.

- Wait 250 ms after `?` or `!`, 400 ms after a full stop, 700 ms otherwise.
- Abbreviations such as "Mr." do not count as a full stop.
- With `SpeechAnalyzer`, if the microphone still hears voice it waits up to 1.5 s more.
- Text still provisional is forced to final, with a 1.5 s fallback.
- Sentences are never cancelled: they are translated and spoken in order.

**Keeping sentence starts with the older recognizer** (`OnDeviceEngine`). Each sentence restarts
the recognizer. The app keeps the last 1.5 s of audio and replays what followed the last
recognized word. It also restarts every 50 s, before Apple's limit of about one minute.

**Automatic language detection** (`SpeechAnalyzerEngine.bestLane`). Two recognizers hear the same
audio, one per language.

- Score = 0.6 × probability that the text is in that language + 0.4 × recognizer confidence.
- A silent recognizer gets 0.6 s more before the sentence is decided.
- If the winning text (2 words or more) is over 80 % another conversation language, it is
  translated as that language.
- Audio already assigned to a closed sentence is discarded, to avoid duplicates.

**Echo protection** (`Audio/AudioEngineManager.swift`). On the loudspeaker, microphone input is
ignored while the translation plays, plus 300 ms. The end time is calculated from buffer
durations, so a missed player callback cannot leave the microphone deaf.

**Not talking over people** (`SessionViewModel.playOrHold`). On the loudspeaker, if new words
appear more than 300 ms after the sentence ended, the voice waits for 600 ms without words, and
never more than 2 s.

**Adaptive speed** (`AudioEngineManager`). With 2 s of audio queued, playback runs at 1.15×; with
4 s, at 1.3×. Pitch does not change.

**Glossary** (`App/GlossaryStore.swift`). Up to 100 terms are given to the recognizer as hints. The
iOS 26 engine also corrects capitalized words that are 1 letter away from a term (2 for terms of
8 letters or more). The measure is edit distance: letters to add, remove or change.

**Tagalog** (`Engines/WhisperEngine.swift`). Audio is converted to 16 kHz mono and cut after 0.8 s
of silence or at 20 s. Whisper `small` transcribes the whole sentence, so there is no live text.
ML Kit translates it. There is no spoken voice.

**Camera** (`Camera/`). Live mode uses VisionKit's scanner; photos use Vision's accurate OCR.

- The source language is chosen per line: by script first (Japanese, Korean, Chinese), then by
  language detection (over 50 %), then the conversation language.
- Labels follow the text's angle, computed from its four corners.
- Translations are cached and run one at a time.

**Study mode** (`App/StudyStore.swift`, `App/StudyPractice.swift`).

- Spaced repetition (review intervals that grow): 1, 3, 7, 14 and 30 days after first-try
  successes.
- Pronunciation is scored with the longest common subsequence: the words said in the right order.
- 90 % matched counts as correct. Words with confidence below 0.5 are marked as unclear.

**Assistant** (`App/ConversationAssistant.swift`). Each request is a new model session with at most
the last 7,000 characters of the conversation. Explanations use guided generation: the model must
fill a fixed data structure.

### Implementation

- **Data model**: a `ConversationExchange` holds both texts, both languages, direction, speaker and
  uncertain words. Older saved files are still readable.
- **Storage**: conversations and study cards are JSON files in `Documents`, written atomically on a
  background queue. Settings and the glossary are in `UserDefaults`.
- **Concurrency**: the project is main-actor by default (code runs on the interface thread unless
  marked otherwise). Audio callbacks are `nonisolated` and share state through locks.
- **Translation sessions**: iOS 26 creates them directly. iOS 18 only offers them through a SwiftUI
  view, so `TranslationBridge` passes requests to a hidden view, with an 8 s timeout.
- **Recovery**: a phone call, a headphone change or an audio engine reset rebuilds the engine and
  audio without losing the conversation.
- **Two-iPhone protocol**: JSON messages `hello`, `phrase`, `translated` and `bye`. Each phone
  recognizes its owner and the other one speaks the result. If a language is missing on one phone,
  the other translates. Sentences said during a disconnection are queued and resent.
- **Security**: the peer connection is encrypted and each invitation must be accepted. Peer
  identity is not verified with certificates.
- **Errors**: engine failures arrive as events and are shown on screen without ending the app.

### Build, update and test

Commands are in [Build and run](#build-and-run). After `git pull`, run `xcodegen generate` again
inside `TranslatorApp/`. Unit tests are in `TranslatorApp/Tests/`. Device behaviour is checked by
hand, using the `[Traductor]` lines in the Xcode console.

### Code map

Paths are inside `TranslatorApp/`.

| I want to change | File |
|---|---|
| Which engine runs | `Sources/Engines/EngineConfiguration.swift` |
| Recognition and language detection | `Sources/Engines/SpeechAnalyzerEngine.swift` |
| Sentence pauses, iOS 18 recognizer | `Sources/Engines/OnDeviceEngine.swift` |
| Translation | `Sources/Engines/TranslationBridge.swift`, `ExternalTranslation.swift` |
| Available languages | `Sources/Engines/ConversationLanguage.swift` |
| Session flow, reply, voice delay | `Sources/App/SessionViewModel.swift` |
| Capture, playback, echo, speed | `Sources/Audio/AudioEngineManager.swift` |
| Microphone and speaker routing | `Sources/Audio/AudioSessionConfigurator.swift`, `AudioInputRouter.swift` |
| Voice gate | `Sources/Audio/VoiceActivityGate.swift` |
| Main screen | `Sources/App/ContentView.swift` |
| Camera | `Sources/Camera/` |
| Two-iPhone mode | `Sources/TwoPhone/` |
| Siri, Live Activity, Control Center | `Sources/Shared/`, `Widgets/` |
| Signing and project settings | `project.yml`, `Config/`, `Podfile` |

### Known limits

- Translation happens sentence by sentence, not word by word.
- On the loudspeaker, speech that overlaps the translated voice is not heard.
- Highlighting of uncertain words only works with the iOS 18 recognizer.
- Automatic language detection needs iOS 26 and is off with Tagalog.
- Camera translation needs iOS 26.
- On iOS 18, translations requested with no screen loaded wait until the app is opened.
- Tagalog recognition quality, delay and battery use have not been verified on a device.
- Study mode pronunciation uses Apple's servers if the language has no on-device recognition.
- ML Kit sends usage and performance metrics (not the text) to Google.
- If a saved JSON file cannot be decoded, the list loads empty and the next save overwrites it.

More background (in Spanish): [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and
[docs/ENGINES.md](docs/ENGINES.md). Both describe earlier stages of the app, so parts of them
differ from the current code. The documentation in `docs/` is written in Spanish.

---

## En español

App de iOS que escucha a la otra persona por el micrófono del iPhone, transcribe, traduce y
reproduce la traducción hablada por los auriculares (o el altavoz) mientras sigue hablando.
El reconocimiento de voz, la traducción y la voz se ejecutan en el propio iPhone, sin cuentas ni
claves de API. Excepciones: ML Kit (traducción del tagalo) envía a Google métricas de uso y
rendimiento, no el texto; en el modo Estudio, la pronunciación y el dictado envían el audio a los
servidores de Apple si el idioma no tiene reconocimiento en el dispositivo; y los idiomas y modelos
se descargan por internet (de Apple, Hugging Face y Google). El modo de dos iPhones envía las
frases al otro teléfono por una conexión directa y cifrada. Las conversaciones guardadas pueden
incluirse en las copias de seguridad del iPhone (iCloud u ordenador).

Para compilar hace falta un Mac con Xcode 26, XcodeGen y CocoaPods. Copia
`TranslatorApp/Config/Local.example.xcconfig` a `Local.xcconfig` (no se sube a git) con tu
identificador de app y tu Team ID, ejecuta `xcodegen generate` dentro de `TranslatorApp/` y abre
`TranslatorApp.xcworkspace`. Guía completa en [docs/SETUP.md](docs/SETUP.md); arquitectura en
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) y estado detallado en
[PROJECT_STATUS.md](PROJECT_STATUS.md) y [docs/MEJORAS.md](docs/MEJORAS.md).

---

## Funcionamiento técnico

Cómo funciona la app por dentro, comprobado en el código fuente. Los tamaños, umbrales y tiempos
son los valores reales del código.

Términos básicos: **ASR** (reconocimiento automático de voz) convierte audio en texto, **TTS**
(texto a voz) convierte texto en audio, y un **motor** es aquí un objeto que ejecuta toda la
cadena ASR → traducción → TTS.

### Tecnologías

| Tecnología | Para qué se usa | Por qué |
|---|---|---|
| Swift 6 (concurrencia estricta), SwiftUI | App e interfaz | El compilador comprueba la seguridad entre hilos |
| `SpeechAnalyzer` / `SpeechTranscriber` (iOS 26) | Reconocedor de voz principal | Una sola sesión continua que separa el texto provisional del definitivo |
| `SFSpeechRecognizer` | Reconocedor en iOS 18, y modo Estudio | Disponible antes de iOS 26 |
| Apple Translation | Traducción de texto | En el dispositivo y gratis |
| `AVSpeechSynthesizer`, `AVAudioEngine` | TTS, captura y reproducción | El TTS se escribe en búferes, así que la app controla la reproducción |
| Accelerate | Medir el volumen del micrófono | Muy barato |
| WhisperKit, Google ML Kit | Reconocimiento y traducción del tagalo | Apple no ofrece tagalo |
| `NaturalLanguage` | Detectar el idioma, separar palabras | En el dispositivo |
| Foundation Models (iOS 26) | Resúmenes, preguntas, explicaciones | El modelo de lenguaje de Apple en el dispositivo |
| VisionKit, Vision | Traducción con la cámara | Texto en vivo y OCR de fotos (leer texto en imágenes) |
| MultipeerConnectivity | Modo de dos iPhones | Sin internet ni servidor |
| ActivityKit, App Intents, WidgetKit | Live Activity, Siri, Centro de Control | Control desde fuera de la app |
| XcodeGen, CocoaPods | Generar el proyecto, ML Kit | El proyecto se edita desde Linux; ML Kit se distribuye como pod |

### Arquitectura

```mermaid
flowchart LR
    Mic[Micrófono integrado] --> Audio[AudioEngineManager]
    Audio --> Gate[VoiceActivityGate]
    Gate --> Router[AudioInputRouter]
    Router --> Engine[TranslationEngine]
    Engine -- eventos --> VM[SessionViewModel]
    VM --> UI[Chat en SwiftUI y Live Activity]
    VM -- voz traducida --> Audio
    Audio --> Out[Auriculares o altavoz]
```

`TranslationEngine` es un protocolo (un contrato): `start`, `stop`, `submit(audio)` y un flujo de
eventos (texto parcial, traducción, audio sintetizado, latencia, errores).
`EngineConfiguration.makeEngine` elige la implementación:

| Motor | Cuándo se usa |
|---|---|
| `WhisperEngine` | El idioma hablado es uno que Apple no tiene (tagalo) |
| `SpeechAnalyzerEngine` | iOS 26 o posterior |
| `OnDeviceEngine` | iOS 18 |
| `HomeServerEngine` | Nunca: un esqueleto sin terminar para un futuro servidor propio |

### Flujo principal

1. **Iniciar** activa la sesión de audio y fuerza el micrófono integrado, para que los auriculares
   no capten tu propia voz.
2. Un único `AVAudioEngine` graba en bloques de 1024 muestras.
3. La puerta de voz solo deja pasar audio cuando alguien está hablando.
4. El motor muestra texto provisional mientras la persona habla.
5. Tras una pausa corta cierra la frase, la traduce y sintetiza la voz.
6. El view model (la lógica de la pantalla) añade el par al chat, actualiza la Live Activity y
   reproduce el audio.
7. **Detener** guarda la conversación entera.

**Responder** (mantener pulsado un botón) suspende el reconocedor principal, lleva el micrófono a
un segundo motor en el sentido contrario y fuerza el altavoz. Al soltar, el micrófono queda
silenciado hasta que la respuesta termina de sonar, con un límite de seguridad de 20 s.

### Algoritmos y técnicas

**Puerta de detección de voz** (`Audio/VoiceActivityGate.swift`). Ahorra batería en los silencios.

- Mide en decibelios el volumen de cada bloque (RMS, la energía media de la señal).
- Aprende el ruido de fondo con una media móvil (97 % valor anterior, 3 % nuevo).
- Es voz lo que está 12 dB por encima del ruido y por encima de -55 dB, en dos bloques seguidos.
- Tras 4 s de silencio se suspende el reconocedor.
- Guarda 1 s del audio anterior, para no perder el principio de la frase.
- El modo de dos iPhones es más estricto (18 dB, -38 dB) para captar solo la voz cercana.

**Segmentación de frases** (`pauseBeforeCommit`, `Engines/OnDeviceEngine.swift`). Decide cuándo
traducir.

- Espera 250 ms tras `?` o `!`, 400 ms tras un punto, 700 ms en los demás casos.
- Las abreviaturas como "Mr." no cuentan como punto.
- Con `SpeechAnalyzer`, si el micrófono sigue oyendo voz espera hasta 1,5 s más.
- El texto aún provisional se fuerza a definitivo, con un respaldo de 1,5 s.
- Las frases nunca se cancelan: se traducen y se dicen en orden.

**Conservar el principio de las frases con el reconocedor antiguo** (`OnDeviceEngine`). Cada frase
reinicia el reconocedor. La app guarda los últimos 1,5 s de audio y vuelve a pasarle lo que sonó
tras la última palabra reconocida. También reinicia cada 50 s, antes del límite de Apple de un
minuto aproximadamente.

**Detección automática de idioma** (`SpeechAnalyzerEngine.bestLane`). Dos reconocedores oyen el
mismo audio, uno por idioma.

- Puntuación = 0,6 × probabilidad de que el texto esté en ese idioma + 0,4 × confianza del
  reconocedor.
- Un reconocedor que no ha dicho nada tiene 0,6 s más antes de decidir la frase.
- Si el texto ganador (2 palabras o más) es en más de un 80 % otro idioma de la conversación, se
  traduce como ese idioma.
- El audio ya asignado a una frase cerrada se descarta, para evitar duplicados.

**Protección contra el eco** (`Audio/AudioEngineManager.swift`). Por el altavoz, se ignora la
entrada del micrófono mientras suena la traducción, más 300 ms. El final se calcula con la duración
de los búferes, así que un aviso perdido del reproductor no puede dejar el micrófono sordo.

**No hablar encima** (`SessionViewModel.playOrHold`). Por el altavoz, si aparecen palabras nuevas
más de 300 ms después de acabar la frase, la voz espera a que pasen 600 ms sin palabras, y nunca
más de 2 s.

**Velocidad adaptativa** (`AudioEngineManager`). Con 2 s de audio en cola se reproduce a 1,15×; con
4 s, a 1,3×. El tono no cambia.

**Glosario** (`App/GlossaryStore.swift`). Se dan al reconocedor hasta 100 términos como pistas. El
motor de iOS 26 además corrige las palabras con mayúscula que estén a 1 letra de un término (2 en
términos de 8 letras o más). La medida es la distancia de edición: letras que hay que añadir,
quitar o cambiar.

**Tagalo** (`Engines/WhisperEngine.swift`). El audio se convierte a 16 kHz mono y se corta tras
0,8 s de silencio o a los 20 s. Whisper `small` transcribe la frase entera, así que no hay texto en
vivo. ML Kit la traduce. No hay voz hablada.

**Cámara** (`Camera/`). El modo en vivo usa el escáner de VisionKit; las fotos, el OCR preciso de
Vision.

- El idioma de origen se elige línea a línea: primero por la escritura (japonés, coreano, chino),
  luego por detección de idioma (más del 50 %) y después el idioma de la conversación.
- Las etiquetas siguen el ángulo del texto, calculado con sus cuatro esquinas.
- Las traducciones se guardan en caché y se hacen de una en una.

**Modo Estudio** (`App/StudyStore.swift`, `App/StudyPractice.swift`).

- Repetición espaciada (intervalos de repaso que crecen): 1, 3, 7, 14 y 30 días tras los aciertos
  a la primera.
- La pronunciación se puntúa con la subsecuencia común más larga: las palabras dichas en el orden
  correcto.
- Con un 90 % acertado cuenta como correcta. Las palabras con confianza menor de 0,5 se marcan como
  poco claras.

**Asistente** (`App/ConversationAssistant.swift`). Cada petición es una sesión nueva del modelo con
como mucho los últimos 7.000 caracteres de la conversación. Las explicaciones usan generación
guiada: el modelo tiene que rellenar una estructura de datos fija.

### Implementación

- **Modelo de datos**: un `ConversationExchange` contiene los dos textos, los dos idiomas, el
  sentido, quién habló y las palabras dudosas. Los archivos guardados antiguos se siguen leyendo.
- **Almacenamiento**: las conversaciones y las tarjetas de estudio son archivos JSON en
  `Documents`, escritos de forma atómica en una cola en segundo plano. Los ajustes y el glosario
  están en `UserDefaults`.
- **Concurrencia**: el proyecto está aislado al main actor por defecto (el código se ejecuta en el
  hilo de la interfaz salvo que se marque otra cosa). Los callbacks de audio son `nonisolated` y
  comparten estado mediante bloqueos (locks).
- **Sesiones de traducción**: en iOS 26 se crean directamente. iOS 18 solo las ofrece a través de
  una vista SwiftUI, así que `TranslationBridge` pasa las peticiones a una vista oculta, con un
  tiempo máximo de 8 s.
- **Recuperación**: una llamada, un cambio de auriculares o un reinicio del motor de audio
  reconstruyen el motor y el audio sin perder la conversación.
- **Protocolo de dos iPhones**: mensajes JSON `hello`, `phrase`, `translated` y `bye`. Cada
  teléfono reconoce a su dueño y el otro dice el resultado. Si a un teléfono le falta un idioma,
  traduce el otro. Las frases dichas durante un corte se ponen en cola y se reenvían.
- **Seguridad**: la conexión entre los dos teléfonos está cifrada y cada invitación hay que
  aceptarla. La identidad del otro no se verifica con certificados.
- **Errores**: los fallos de los motores llegan como eventos y se muestran en pantalla sin cerrar
  la app.

### Compilar, actualizar y probar

Los comandos están en [Build and run](#build-and-run). Tras `git pull`, vuelve a ejecutar
`xcodegen generate` dentro de `TranslatorApp/`. Las pruebas unitarias están en
`TranslatorApp/Tests/`. El comportamiento en el dispositivo se comprueba a mano, con las líneas
`[Traductor]` de la consola de Xcode.

### Mapa del código

Las rutas son relativas a `TranslatorApp/`.

| Quiero cambiar | Archivo |
|---|---|
| Qué motor se usa | `Sources/Engines/EngineConfiguration.swift` |
| Reconocimiento y detección de idioma | `Sources/Engines/SpeechAnalyzerEngine.swift` |
| Pausas de frase, reconocedor de iOS 18 | `Sources/Engines/OnDeviceEngine.swift` |
| Traducción | `Sources/Engines/TranslationBridge.swift`, `ExternalTranslation.swift` |
| Idiomas disponibles | `Sources/Engines/ConversationLanguage.swift` |
| Flujo de la sesión, responder, retraso de la voz | `Sources/App/SessionViewModel.swift` |
| Captura, reproducción, eco, velocidad | `Sources/Audio/AudioEngineManager.swift` |
| Encaminado de micrófono y altavoz | `Sources/Audio/AudioSessionConfigurator.swift`, `AudioInputRouter.swift` |
| Puerta de voz | `Sources/Audio/VoiceActivityGate.swift` |
| Pantalla principal | `Sources/App/ContentView.swift` |
| Cámara | `Sources/Camera/` |
| Modo de dos iPhones | `Sources/TwoPhone/` |
| Siri, Live Activity, Centro de Control | `Sources/Shared/`, `Widgets/` |
| Firma y ajustes del proyecto | `project.yml`, `Config/`, `Podfile` |

### Límites conocidos

- La traducción es frase a frase, no palabra a palabra.
- Por el altavoz, lo que se diga mientras suena la voz traducida no se oye.
- El resaltado de palabras dudosas solo funciona con el reconocedor de iOS 18.
- La detección automática de idioma necesita iOS 26 y se desactiva con el tagalo.
- La traducción con la cámara necesita iOS 26.
- En iOS 18, las traducciones pedidas sin ninguna pantalla cargada esperan a que se abra la app.
- La calidad del reconocimiento del tagalo, su retraso y su consumo de batería no se han verificado
  en un dispositivo.
- La pronunciación del modo Estudio usa los servidores de Apple si el idioma no tiene
  reconocimiento en el dispositivo.
- ML Kit envía a Google métricas de uso y rendimiento (no el texto).
- Si un archivo JSON guardado no se puede leer, la lista se carga vacía y el siguiente guardado lo
  sobrescribe.

Más contexto: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) y [docs/ENGINES.md](docs/ENGINES.md).
Los dos describen etapas anteriores de la app, así que en parte difieren del código actual. La
documentación de `docs/` está en español.
