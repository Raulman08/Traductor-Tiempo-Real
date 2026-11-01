import SwiftUI

/// Sección "Asistente" en el detalle de una conversación guardada: resumen (que se guarda con la
/// conversación) y preguntas libres. Ver `ConversationAssistant`.
@available(iOS 26.0, *)
struct ConversationAssistantSection: View {
    let store: ConversationStore
    let conversation: SavedConversation

    @State private var isSummarizing = false
    @State private var question = ""
    @State private var answer: String?
    @State private var isAnswering = false
    @State private var errorMessage: String?

    /// El resumen se lee del store (no de `conversation`, que es una copia de cuando se abrió la
    /// pantalla) para que aparezca en cuanto se genera.
    private var summary: String? {
        store.conversations.first { $0.id == conversation.id }?.summary
    }

    var body: some View {
        Section("Asistente") {
            if let reason = ConversationAssistant.unavailableReason {
                Label(reason, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                summaryContent
                questionContent
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    @ViewBuilder
    private var summaryContent: some View {
        if let summary {
            Text(summary)
                .font(.system(size: 15))
                .textSelection(.enabled)
        }
        Button {
            Task { await summarize() }
        } label: {
            if isSummarizing {
                HStack {
                    ProgressView()
                    Text("Resumiendo…")
                }
            } else {
                Label(summary == nil ? String(localized: "Resumir conversación") : String(localized: "Volver a resumir"), systemImage: String(localized: "sparkles"))
            }
        }
        .disabled(isSummarizing)
    }

    @ViewBuilder
    private var questionContent: some View {
        HStack {
            TextField("Pregunta algo (p. ej. ¿qué precio dijo?)", text: $question, axis: .vertical)
                .submitLabel(.send)
                .onSubmit { Task { await ask() } }
            if isAnswering {
                ProgressView()
            } else {
                Button {
                    Task { await ask() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Preguntar")
            }
        }
        if let answer {
            Text(answer)
                .font(.system(size: 15))
                .textSelection(.enabled)
        }
    }

    private func summarize() async {
        isSummarizing = true
        errorMessage = nil
        defer { isSummarizing = false }
        do {
            let summary = try await ConversationAssistant.summarize(conversation)
            store.setSummary(summary, for: conversation.id)
        } catch {
            errorMessage = String(localized: "No se pudo generar el resumen: \(error.localizedDescription)")
        }
    }

    private func ask() async {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isAnswering else { return }
        isAnswering = true
        errorMessage = nil
        defer { isAnswering = false }
        do {
            answer = try await ConversationAssistant.ask(trimmed, about: conversation)
        } catch {
            errorMessage = String(localized: "No se pudo responder: \(error.localizedDescription)")
        }
    }
}
