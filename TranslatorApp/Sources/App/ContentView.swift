import SwiftUI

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

            latencyBreakdown
        }
        .padding()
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
