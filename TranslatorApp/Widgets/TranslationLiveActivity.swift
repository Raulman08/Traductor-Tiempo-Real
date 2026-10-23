import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// La conversación en la pantalla de bloqueo y la Dynamic Island: si escucha o está en pausa,
/// cuánto dura, la última frase traducida, y botones para pausar, reanudar o detener sin abrir
/// la app. La crea y la actualiza `LiveActivityController` (en la app).
struct TranslationLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TranslationActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    StatusLabel(state: context.state)
                    Spacer()
                    ElapsedView(context: context)
                }
                LastPhraseView(state: context.state, translationLines: 3)
                ControlsRow(state: context.state)
            }
            .padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StatusLabel(state: context.state)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ElapsedView(context: context)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        LastPhraseView(state: context.state, translationLines: 2)
                        ControlsRow(state: context.state)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "waveform")
                    .foregroundStyle(context.state.status.color)
            } compactTrailing: {
                ElapsedView(context: context)
                    .frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "waveform")
                    .foregroundStyle(context.state.status.color)
            }
        }
    }
}

private extension TranslationActivityAttributes.ContentState.Status {
    var color: Color {
        switch self {
        case .listening: .green
        case .paused: .orange
        }
    }

    var title: String {
        switch self {
        case .listening: "Escuchando"
        case .paused: "En pausa"
        }
    }
}

private struct StatusLabel: View {
    let state: TranslationActivityAttributes.ContentState

    var body: some View {
        Label {
            Text(state.status.title)
                .font(.subheadline.weight(.semibold))
        } icon: {
            Image(systemName: "waveform")
                .foregroundStyle(state.status.color)
        }
    }
}

/// Tiempo desde que empezó la conversación; en pausa no corre, así que no se muestra.
private struct ElapsedView: View {
    let context: ActivityViewContext<TranslationActivityAttributes>

    var body: some View {
        if context.state.status == .listening {
            Text(context.attributes.startedAt, style: .timer)
                .font(.subheadline.monospacedDigit())
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.secondary)
        } else {
            Image(systemName: "pause.fill")
                .foregroundStyle(.orange)
        }
    }
}

private struct LastPhraseView: View {
    let state: TranslationActivityAttributes.ContentState
    let translationLines: Int

    var body: some View {
        if state.translation.isEmpty {
            Text("Aquí saldrá la última frase traducida.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.isMine ? "Tú: \(state.original)" : state.original)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(state.translation)
                    .font(.headline)
                    .lineLimit(translationLines)
            }
        }
    }
}

/// Pausa (o Reanudar) y Detener. Pausa y Detener funcionan sin abrir la app; Reanudar la abre
/// (iOS no deja volver a grabar el micrófono en segundo plano).
private struct ControlsRow: View {
    let state: TranslationActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 8) {
            if state.status == .listening {
                Button(intent: PauseTranslationIntent()) {
                    Label("Pausa", systemImage: "pause.fill")
                        .frame(maxWidth: .infinity)
                }
            } else {
                Button(intent: ResumeTranslationIntent()) {
                    Label("Reanudar", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
            }
            Button(intent: StopTranslationIntent()) {
                Label("Detener", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .tint(.red)
        }
        .buttonStyle(.bordered)
        .font(.subheadline.weight(.semibold))
    }
}
