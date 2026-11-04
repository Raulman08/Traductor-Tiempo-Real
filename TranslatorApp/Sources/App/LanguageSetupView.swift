import Speech
import SwiftUI
@preconcurrency import Translation

/// Preparar un idioma que aún no está en el iPhone (se abre al elegirlo en `LanguagePickerView`).
/// Necesita dos descargas, y las empieza solas al abrirse:
///
/// - **Reconocimiento de voz** (`SpeechTranscriber`, iOS 26): la descarga la app, con barra de
///   progreso (`AssetInstallationRequest.progress`).
/// - **Traducción**: solo se puede pedir con el aviso del sistema (`prepareTranslation()`), que
///   necesita una pantalla visible: desde la vista oculta que traduce no salía nunca y el idioma no
///   se descargaba (bug 24/10/2026, japonés). Apple no da el progreso: se comprueba cada 2 s si ya
///   está, y se explica dónde descargarlo a mano si el aviso no sale o no termina.
struct LanguageSetupView: View {
    let language: ConversationLanguage
    /// El otro idioma de la conversación: la traducción tiene que ser entre los dos.
    var partner: ConversationLanguage = .mine
    let onDone: () -> Void

    private enum Part: Equatable {
        case checking
        case missing
        case downloading
        case installed
        case failed(String)
    }

    @State private var speech: Part = .checking
    @State private var translation: Part = .checking
    @State private var speechProgress: Progress?
    /// Al ponerse, `.translationTask` lanza el aviso del sistema para descargar la traducción.
    @State private var translationRequest: TranslationSession.Configuration?

    private var isReady: Bool { speech == .installed && translation == .installed }

    /// Si la traducción va con ML Kit (un idioma que Apple no tiene): se descarga aquí, sin avisos.
    private var usesExternalTranslation: Bool { language.isExternal || partner.isExternal }

    var body: some View {
        List {
            Section {
                partRow(speech, progress: speechProgress)
                if case .failed = speech {
                    Button("Reintentar") { Task { await downloadSpeech() } }
                }
            } header: {
                Text("Reconocimiento de voz")
            } footer: {
                Text(language.isExternal
                     ? String(localized: "Para entender lo que se dice en \(language.name). Es una descarga grande: mejor con wifi.")
                     : String(localized: "Para entender lo que se dice en \(language.name)."))
            }

            Section {
                partRow(translation, progress: nil)
                if translation == .missing || isFailed(translation) {
                    Button("Descargar traducción") { requestTranslationDownload() }
                }
            } header: {
                Text("Traducción")
            } footer: {
                if usesExternalTranslation {
                    Text("Se descarga aquí, unos 30 MB por idioma. Después funciona sin conexión.")
                } else {
                    Text("Al descargar, el iPhone te pide permiso con un aviso. Si no sale o no termina, descárgalo tú en \(ConversationLanguage.translationSettingsPath) → \(language.name.prefix(1).uppercased() + language.name.dropFirst()), y vuelve aquí.")
                }
            }

            Section {
                Button(isReady ? String(localized: "Listo") : String(localized: "Usar aunque no esté descargado"), action: onDone)
                    .font(.system(size: 17, weight: .semibold))
            } footer: {
                if !isReady {
                    Text("Si lo usas sin descargar, la primera frase puede tardar o fallar mientras se descarga.")
                }
            }
        }
        .navigationTitle(language.name.prefix(1).uppercased() + language.name.dropFirst())
        .navigationBarTitleDisplayMode(.inline)
        .translationTask(translationRequest) { session in
            do {
                try await session.prepareTranslation()
            } catch {
                // Cancelado o sin aviso: que no se quede "Descargando…" para siempre.
                print("[Traductor] Descarga de la traducción (\(language.identifier)): \(error)")
                if !(await language.isTranslationInstalled(with: partner)) {
                    translation = .failed(String(localized: "No se ha podido descargar desde aquí. Descárgala en Ajustes (abajo)."))
                }
            }
        }
        .task {
            speech = await language.isSpeechModelInstalled() ? .installed : .missing
            if speech == .missing { await downloadSpeech() }
        }
        .task {
            // La traducción: se pide al abrir y se va comprobando hasta que esté (la descarga
            // la hace el sistema, también si se hace desde Ajustes).
            translation = await language.isTranslationInstalled(with: partner) ? .installed : .missing
            if translation == .missing { requestTranslationDownload() }
            while !Task.isCancelled, translation != .installed {
                try? await Task.sleep(for: .seconds(2))
                if await language.isTranslationInstalled(with: partner) {
                    translation = .installed
                    NotificationCenter.default.post(name: ConversationLanguage.translationDownloaded, object: nil)
                }
            }
        }
    }

    @ViewBuilder
    private func partRow(_ part: Part, progress: Progress?) -> some View {
        switch part {
        case .checking:
            HStack {
                ProgressView()
                Text("Comprobando…").foregroundStyle(.secondary)
            }
        case .missing:
            Label("No descargado", systemImage: "arrow.down.circle")
                .foregroundStyle(.orange)
        case .downloading:
            VStack(alignment: .leading, spacing: 6) {
                if let progress {
                    ProgressView(progress)
                } else {
                    // Sin porcentaje (la traducción la descarga el sistema).
                    HStack {
                        ProgressView()
                        Text("Descargando… puede tardar unos minutos").foregroundStyle(.secondary)
                    }
                }
            }
        case .installed:
            Label("Descargado", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        }
    }

    private func isFailed(_ part: Part) -> Bool {
        if case .failed = part { return true }
        return false
    }

    private func requestTranslationDownload() {
        translation = .downloading
        if usesExternalTranslation {
            Task {
                do {
                    try await ExternalTranslation.shared.download(language, partner)
                    translation = .installed
                } catch {
                    translation = .failed(String(localized: "No se pudo descargar: \(error.localizedDescription)"))
                }
            }
            return
        }
        if translationRequest == nil {
            translationRequest = TranslationSession.Configuration(
                source: language.translationLanguage,
                target: partner.translationLanguage
            )
        } else {
            // Volver a lanzar el aviso.
            translationRequest?.invalidate()
        }
    }

    private func downloadSpeech() async {
        if language.isExternal {
            speech = .downloading
            do {
                try await WhisperModelStore.shared.download { progress in
                    Task { @MainActor in speechProgress = progress }
                }
                speechProgress = nil
                speech = .installed
            } catch {
                speechProgress = nil
                speech = .failed(String(localized: "No se pudo descargar: \(error.localizedDescription)"))
            }
            return
        }
        guard #available(iOS 26.0, *) else {
            speech = .installed
            return
        }
        speech = .downloading
        do {
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language.locale) else {
                speech = .failed(String(localized: "Este iPhone no reconoce el \(language.name)."))
                return
            }
            await ConversationLanguage.makeRoomForSpeechModels(keeping: [locale, partner.locale])
            let transcriber = SpeechTranscriber(
                locale: locale,
                transcriptionOptions: [],
                reportingOptions: [],
                attributeOptions: []
            )
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                speechProgress = request.progress
                try await request.downloadAndInstall()
            }
            speechProgress = nil
            speech = .installed
        } catch {
            speechProgress = nil
            speech = .failed(String(localized: "No se pudo descargar: \(error.localizedDescription)"))
        }
    }
}
