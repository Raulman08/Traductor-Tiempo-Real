import AVFoundation
import SwiftUI
@preconcurrency import Translation

/// Minimal screen for Fase 0: start/stop button, status indicator and the per-stage latency
/// breakdown. The real pipeline wiring (Fase 1) will populate `latency` as the engine runs.
struct ContentView: View {
    @State private var viewModel = SessionViewModel()

    var body: some View {
        VStack(spacing: 24) {
            statusLabel

            Button(action: viewModel.toggle) {
                Label(buttonTitle, systemImage: buttonSymbol)
                    .font(.title2)
                    .padding()
            }
            .buttonStyle(.borderedProminent)

            transcriptView

            translationView

            if viewModel.isTranslating {
                HStack(spacing: 6) {
                    ProgressView()
                    Text("Traduciendo…")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if let lastError = viewModel.lastError {
                Text(lastError)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }

            latencyBreakdown
        }
        .padding()
        .background(TranslationSessionHost())
        .task {
            // Pide el permiso de micrófono en cuanto se abre la pantalla, no al pulsar
            // "Iniciar": si el aviso del sistema todavía está pendiente cuando arranca
            // `AVAudioEngine`, la captura empieza "a medias" y la primera sesión no escucha
            // nada aunque no haya ningún error visible.
            let granted = await AVAudioApplication.requestRecordPermission()
            if !granted {
                viewModel.reportMicrophonePermissionDenied()
            }
        }
    }

    private var transcriptView: some View {
        Text(viewModel.transcript.isEmpty ? "—" : viewModel.transcript)
            .font(.body)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .frame(minHeight: 40)
    }

    private var translationView: some View {
        Text(viewModel.translation.isEmpty ? "—" : viewModel.translation)
            .font(.title3.weight(.medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(.primary)
            .frame(minHeight: 60)
    }

    private var statusLabel: some View {
        switch viewModel.state {
        case .idle:
            Text("Detenido").foregroundStyle(.secondary)
        case .listening:
            Text("Escuchando…").foregroundStyle(.green)
        case .error(let message):
            Text(message).foregroundStyle(.red)
        }
    }

    private var buttonTitle: String {
        viewModel.state == .listening ? "Detener" : "Iniciar"
    }

    private var buttonSymbol: String {
        viewModel.state == .listening ? "stop.circle.fill" : "play.circle.fill"
    }

    private var latencyBreakdown: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(PipelineStage.allCases, id: \.self) { stage in
                HStack {
                    Text(stage.rawValue.capitalized)
                    Spacer()
                    Text(latencyText(for: stage))
                }
                .font(.caption.monospaced())
            }
        }
    }

    private func latencyText(for stage: PipelineStage) -> String {
        guard let duration = viewModel.latency.lastDurations[stage] else { return "—" }
        return duration.formatted()
    }
}

#Preview {
    ContentView()
}

/// Vista invisible montada una sola vez, durante toda la vida de `ContentView`, para obtener la
/// `TranslationSession` que `OnDeviceEngine` necesita — es la única forma documentada de
/// conseguir una (ver docs/ENGINES.md y docs/DECISIONS.md). Drena `TranslationBridge.shared`
/// mientras esta vista exista, que es siempre que la app está en pantalla.
private struct TranslationSessionHost: View {
    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .translationTask(
                source: Locale.Language(identifier: "en"),
                target: Locale.Language(identifier: "es")
            ) { session in
                try? await session.prepareTranslation()
                for await request in TranslationBridge.shared.requests() {
                    do {
                        let response = try await session.translate(request.text)
                        request.continuation.resume(returning: response.targetText)
                    } catch {
                        request.continuation.resume(throwing: error)
                    }
                }
            }
    }
}
