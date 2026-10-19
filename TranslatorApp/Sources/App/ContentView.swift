import AVFoundation
import SwiftUI
@preconcurrency import Translation

/// Pantalla principal: la traducción es la protagonista (texto grande, centrado); todo lo
/// demás (transcripción, estado, latencia) queda deliberadamente en segundo plano. Las
/// transiciones de estado usan springs críticamente amortiguados (sin rebote: esto no es un
/// gesto con momentum, es una respuesta de la app) — ver docs/DECISIONS.md si se toca el motivo.
struct ContentView: View {
    @State private var viewModel = SessionViewModel()
    @State private var showLatencyDetail = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            backgroundGradient

            VStack(spacing: 0) {
                statusPill
                    .padding(.top, 12)

                Spacer(minLength: 24)

                VStack(spacing: 16) {
                    transcriptView
                    translationView
                    historyView
                }
                .padding(.horizontal, 28)

                Spacer(minLength: 24)

                micButton
                    .padding(.bottom, 8)

                latencyDisclosure
                    .padding(.bottom, 16)
            }
            .padding(.horizontal, 20)
        }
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

    // MARK: - Fondo

    private var backgroundGradient: some View {
        LinearGradient(
            colors: [Color(.systemBackground), Color.accentColor.opacity(0.06)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    // MARK: - Estado

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            Text(statusText)
                .font(.subheadline.weight(.medium))
                .contentTransition(.opacity)
        }
        .foregroundStyle(statusColor)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(statusColor.opacity(0.25)))
        .animation(.spring(response: 0.35, dampingFraction: 1.0), value: statusText)
    }

    private var statusText: String {
        switch viewModel.state {
        case .idle: "Detenido"
        case .listening: viewModel.isTranslating ? "Traduciendo…" : "Escuchando…"
        case .error: "Necesita atención"
        }
    }

    private var statusColor: Color {
        switch viewModel.state {
        case .idle: .secondary
        case .listening: viewModel.isTranslating ? .orange : .green
        case .error: .red
        }
    }

    // MARK: - Contenido principal

    private var transcriptView: some View {
        Text(viewModel.transcript.isEmpty ? " " : viewModel.transcript)
            .font(.callout)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .frame(minHeight: 36)
            .contentTransition(.opacity)
            .animation(.spring(response: 0.3, dampingFraction: 1.0), value: viewModel.transcript)
    }

    private var translationView: some View {
        Group {
            if case .error(let message) = viewModel.state {
                Text(message)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.red)
            } else {
                Text(viewModel.translation.isEmpty ? "Pulsa el micrófono para empezar" : viewModel.translation)
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .foregroundStyle(viewModel.translation.isEmpty ? .secondary : .primary)
            }
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.6)
        .contentTransition(.opacity)
        .animation(.spring(response: 0.35, dampingFraction: 1.0), value: viewModel.translation)
        .animation(.spring(response: 0.35, dampingFraction: 1.0), value: viewModel.state)
        .frame(minHeight: 120)
    }

    /// Traducciones anteriores de esta sesión, de más a menos reciente — deliberadamente en
    /// texto pequeño y sin animación de layout (ya tuvimos un bug de interfaz "rebotando" por un
    /// `.frame()` cambiando en bucle; esta vista no cambia de tamaño sola, solo cuando entra un
    /// elemento nuevo en `history`, así que un fundido simple es seguro).
    private var historyView: some View {
        VStack(spacing: 6) {
            ForEach(Array(viewModel.history.enumerated()), id: \.offset) { index, text in
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .opacity(1 - (Double(index) * 0.22))
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 1.0), value: viewModel.history)
    }

    // MARK: - Botón de micrófono

    private var micButton: some View {
        // El anillo pulsante (`TimelineView`, se redibuja sin parar mientras escucha) va fuera
        // del botón a propósito: si comparte el mismo `.animation(value:)` que el botón, SwiftUI
        // intenta animar ese redibujado continuo y el botón entero parece "rebotar" en bucle.
        ZStack {
            if viewModel.state == .listening && !reduceMotion {
                pulsingRing
            }
            Button(action: viewModel.toggle) {
                ZStack {
                    Circle()
                        .fill(micButtonColor.gradient)
                        .frame(width: 84, height: 84)
                        .shadow(color: micButtonColor.opacity(0.4), radius: 12, y: 4)
                    Image(systemName: micButtonSymbol)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .buttonStyle(PressableButtonStyle())
            .sensoryFeedback(.impact(weight: .medium), trigger: viewModel.state)
            .animation(.spring(response: 0.3, dampingFraction: 1.0), value: viewModel.state)
            .accessibilityLabel(viewModel.state == .listening ? "Detener" : "Iniciar traducción")
            .accessibilityHint(
                viewModel.state == .listening
                    ? "Detiene la escucha y la traducción"
                    : "Empieza a escuchar y traducir en voz alta"
            )
        }
    }

    private var pulsingRing: some View {
        // Tamaño de layout FIJO (84x84, igual que el botón) y el crecimiento solo con
        // `scaleEffect`, que es puramente visual y no afecta al layout. Cambiar el `.frame` en
        // cada fotograma (como se hacía antes) hace que el `ZStack` se reajuste al hijo más
        // grande sin parar, y toda la pantalla alrededor "rebota" para compensar.
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            Circle()
                .stroke(Color.red.opacity(0.35 * (1 - phase)), lineWidth: 3)
                .frame(width: 84, height: 84)
                .scaleEffect(1 + phase * 0.55)
        }
    }

    private var micButtonColor: Color {
        switch viewModel.state {
        case .idle: .accentColor
        case .listening: .red
        case .error: .accentColor
        }
    }

    private var micButtonSymbol: String {
        viewModel.state == .listening ? "stop.fill" : "mic.fill"
    }

    // MARK: - Latencia (info de depuración, oculta por defecto)

    private var latencyDisclosure: some View {
        DisclosureGroup(isExpanded: $showLatencyDetail) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(PipelineStage.allCases, id: \.self) { stage in
                    HStack {
                        Text(stage.rawValue.capitalized)
                        Spacer()
                        Text(latencyText(for: stage))
                    }
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 8)
        } label: {
            Text("Detalles técnicos")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .tint(.secondary)
    }

    private func latencyText(for stage: PipelineStage) -> String {
        guard let duration = viewModel.latency.lastDurations[stage] else { return "—" }
        return duration.formatted()
    }
}

/// Feedback instantáneo al tocar (no al soltar): la escala cambia en cuanto `isPressed` pasa a
/// `true`, con un spring crítico (sin rebote) — ver docs/apple-design sobre por qué la
/// respuesta al tacto no puede esperar al gesto completo.
private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 1.0), value: configuration.isPressed)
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
