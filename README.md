# Traductor — real-time speech translator for iPhone

An iOS app that listens to the person in front of you through the iPhone microphone,
transcribes what they say, translates it and speaks the translation through your headphones
(or the speaker) while they keep talking. Everything runs on the device: no account, no cloud
service and no API keys.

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

## Project structure

```
TranslatorApp/
  project.yml          XcodeGen project definition
  Podfile              Google ML Kit (Tagalog translation)
  Config/              Base.xcconfig + Local.example.xcconfig (signing placeholders)
  Resources/           Info.plist and localized permission strings
  Sources/
    App/               SwiftUI screens, session view model, storage, glossary, study mode
    Audio/             AVAudioEngine capture, audio session, routing, voice activity gate
    Camera/            Live Text scanner and photo translation
    Engines/           TranslationEngine protocol and engines (on-device, SpeechAnalyzer, Whisper)
    Metrics/           Latency recorder
    Shared/            Code shared with the widget extension (Live Activity, App Intents)
    TwoPhone/          Peer-to-peer two-iPhone mode
  Widgets/             Live Activity and Control Center button
  Tests/               Unit tests
docs/                  Architecture, engines, decisions, limitations, roadmap, development log
```

The documentation in `docs/` is written in Spanish.

## Privacy

- Audio, transcripts and translations are processed on the device with Apple's Speech,
  Translation and Foundation Models frameworks. Nothing is sent to a server operated by this
  project.
- Network access is only used to download language resources: Apple translation languages,
  the Whisper model (Tagalog recognition) and ML Kit translation models.
- Saved conversations and study cards stay in the app's local storage.
- The repository contains no personal data, credentials or keys. Personal signing settings go
  in `TranslatorApp/Config/Local.xcconfig`, which is git-ignored.

## License

License not yet chosen. Until a `LICENSE` file is added, all rights are reserved by the author.

---

## En español

App de iOS que escucha a la otra persona por el micrófono del iPhone, transcribe, traduce y
reproduce la traducción hablada por los auriculares (o el altavoz) mientras sigue hablando.
Todo funciona en el propio iPhone, sin cuentas, sin servicios en la nube y sin claves de API.

Para compilar hace falta un Mac con Xcode 26, XcodeGen y CocoaPods. Copia
`TranslatorApp/Config/Local.example.xcconfig` a `Local.xcconfig` (no se sube a git) con tu
identificador de app y tu Team ID, ejecuta `xcodegen generate` dentro de `TranslatorApp/` y abre
`TranslatorApp.xcworkspace`. Guía completa en [docs/SETUP.md](docs/SETUP.md); arquitectura en
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) y estado detallado en
[PROJECT_STATUS.md](PROJECT_STATUS.md) y [docs/MEJORAS.md](docs/MEJORAS.md).
