import AVFoundation
import SwiftUI

/// Pantalla "Repaso" (paso 12 de docs/MEJORAS.md): las frases guardadas para aprender inglés,
/// cuántas tocan hoy y el acceso al repaso con tarjetas. Lista nativa, como las otras pantallas
/// de utilidad (`SavedConversationsView`, `GlossaryView`).
struct StudyView: View {
    let store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State private var isReviewing = false

    var body: some View {
        NavigationStack {
            Group {
                if store.cards.isEmpty {
                    ContentUnavailableView(
                        "Sin frases para repasar",
                        systemImage: "graduationcap",
                        description: Text(
                            "Mantén pulsada una frase del chat o de una conversación guardada y elige «Guardar para repasar»."
                        )
                    )
                } else {
                    List {
                        Section {
                            Button {
                                isReviewing = true
                            } label: {
                                Label(reviewButtonTitle, systemImage: "play.fill")
                                    .font(.system(size: 17, weight: .semibold))
                            }
                            .disabled(store.dueCards.isEmpty)
                        } footer: {
                            Text("Cada acierto aleja el siguiente repaso (1, 3, 7, 14 y 30 días). Si fallas, la frase vuelve al principio.")
                        }

                        Section("Todas (\(store.cards.count))") {
                            ForEach(store.cards) { card in
                                NavigationLink(value: card.id) {
                                    row(for: card)
                                }
                            }
                            .onDelete { offsets in
                                let ids = offsets.map { store.cards[$0].id }
                                ids.forEach { store.delete($0) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Repaso")
            .navigationDestination(for: UUID.self) { id in
                StudyCardDetailView(store: store, cardID: id)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $isReviewing) {
                // Se le pasan las que tocan AHORA: la sesión trabaja sobre esa lista aunque
                // cambien las fechas al ir respondiendo.
                StudyReviewView(store: store, cards: store.dueCards)
            }
        }
    }

    private var reviewButtonTitle: String {
        switch store.dueCards.count {
        case 0: "Nada que repasar hoy"
        case 1: "Repasar 1 frase"
        case let count: "Repasar \(count) frases"
        }
    }

    private func row(for card: StudyCard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.english)
                .font(.system(size: 16, weight: .semibold))
            Text(card.spanish)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            Text(Self.progressText(for: card))
                .font(.system(size: 12))
                .foregroundStyle(card.dueAt <= .now ? Color.orange : Color.secondary)
        }
        .padding(.vertical, 2)
    }

    static func progressText(for card: StudyCard) -> String {
        let level = "Nivel \(card.level) de \(StudyStore.intervals.count - 1)"
        if card.dueAt <= .now {
            return "\(level) · para repasar hoy"
        }
        return "\(level) · próximo repaso: \(card.dueAt.formatted(.dateTime.day().month(.abbreviated)))"
    }
}

// MARK: - Detalle de una frase

private struct StudyCardDetailView: View {
    let store: StudyStore
    let cardID: UUID

    private var card: StudyCard? {
        store.cards.first { $0.id == cardID }
    }

    var body: some View {
        if let card {
            List {
                Section("Inglés") {
                    HStack(alignment: .firstTextBaseline) {
                        Text(card.english)
                            .font(.system(size: 20, weight: .semibold))
                            .textSelection(.enabled)
                        Spacer()
                        PronounceButton(text: card.english)
                    }
                }
                Section("Español") {
                    Text(card.spanish)
                        .textSelection(.enabled)
                }
                if #available(iOS 26.0, *) {
                    StudyExplanationSection(store: store, card: card)
                }
                Section {
                    Text(StudyView.progressText(for: card))
                        .foregroundStyle(.secondary)
                    Text("Repasada \(card.timesReviewed) \(card.timesReviewed == 1 ? "vez" : "veces")")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Frase")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// "Explicar con IA": vocabulario y gramática de la frase, con Apple Intelligence en el iPhone.
/// Se guarda con la tarjeta y se ve también en el repaso.
@available(iOS 26.0, *)
private struct StudyExplanationSection: View {
    let store: StudyStore
    let card: StudyCard
    @State private var isExplaining = false
    @State private var errorMessage: String?

    var body: some View {
        Section("Explicación") {
            if let reason = ConversationAssistant.unavailableReason {
                Label(reason, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                if let explanation = card.explanation {
                    Text(explanation)
                        .font(.system(size: 15))
                        .textSelection(.enabled)
                }
                Button {
                    Task { await explain() }
                } label: {
                    if isExplaining {
                        HStack {
                            ProgressView()
                            Text("Explicando…")
                        }
                    } else {
                        Label(card.explanation == nil ? "Explicar con IA" : "Volver a explicar", systemImage: "sparkles")
                    }
                }
                .disabled(isExplaining)
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func explain() async {
        isExplaining = true
        errorMessage = nil
        defer { isExplaining = false }
        do {
            let explanation = try await ConversationAssistant.explain(english: card.english, spanish: card.spanish)
            store.setExplanation(explanation, for: card.id)
        } catch {
            errorMessage = "No se pudo explicar: \(error.localizedDescription)"
        }
    }
}

// MARK: - Repaso con tarjetas

/// Una tarjeta cada vez: el español a la vista, intentar decirlo en inglés, "Ver respuesta"
/// (con pronunciación), y "No la sabía" / "La sabía". Las falladas vuelven al final de esta
/// misma sesión.
private struct StudyReviewView: View {
    let store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State private var queue: [StudyCard]
    @State private var showAnswer = false
    @State private var reviewedCount = 0
    @State private var knownCount = 0

    init(store: StudyStore, cards: [StudyCard]) {
        self.store = store
        _queue = State(initialValue: cards)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let card = queue.first {
                    cardView(card)
                } else {
                    finishedView
                }
            }
            .padding(24)
            .navigationTitle(queue.isEmpty ? "Repaso" : "Quedan \(queue.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
    }

    private func cardView(_ card: StudyCard) -> some View {
        VStack(spacing: 28) {
            Spacer()
            VStack(spacing: 12) {
                Text("¿Cómo se dice en inglés?")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                Text(card.spanish)
                    .font(.system(size: 26, weight: .semibold))
                    .multilineTextAlignment(.center)
            }
            if showAnswer {
                VStack(spacing: 14) {
                    Divider()
                    Text(card.english)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.tint)
                        .multilineTextAlignment(.center)
                    PronounceButton(text: card.english)
                    // La explicación se lee del store por si se generó en el detalle.
                    if let explanation = store.cards.first(where: { $0.id == card.id })?.explanation {
                        Text(explanation)
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            Spacer()
            if showAnswer {
                HStack(spacing: 14) {
                    answerButton("No la sabía", color: .red) { answer(card, knewIt: false) }
                    answerButton("La sabía", color: .green) { answer(card, knewIt: true) }
                }
            } else {
                answerButton("Ver respuesta", color: .accentColor) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 1.0)) { showAnswer = true }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: reviewedCount)
    }

    private func answerButton(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(color)
        .controlSize(.large)
    }

    private var finishedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)
            Text("¡Repaso terminado!")
                .font(.system(size: 24, weight: .semibold))
            Text("\(reviewedCount) respuestas · \(knownCount) acertadas")
                .foregroundStyle(.secondary)
            Button("Cerrar") { dismiss() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
        }
    }

    private func answer(_ card: StudyCard, knewIt: Bool) {
        store.review(card.id, knewIt: knewIt)
        reviewedCount += 1
        if knewIt { knownCount += 1 }
        var remaining = queue
        remaining.removeFirst()
        if !knewIt {
            remaining.append(card)
        }
        showAnswer = false
        queue = remaining
    }
}

// MARK: - Pronunciación

/// Botón de altavoz que lee la frase en inglés con la mejor voz instalada.
struct PronounceButton: View {
    let text: String

    var body: some View {
        Button {
            Pronunciation.shared.speak(text)
        } label: {
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 18))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Escuchar pronunciación")
    }
}

/// Un único sintetizador para toda la pantalla de repaso (uno por botón cortaría la voz al
/// redibujar). `speak(_:)` reproduce por la salida normal del sistema; no usa el motor de audio
/// de la traducción en vivo.
@MainActor
final class Pronunciation {
    static let shared = Pronunciation()
    private let synthesizer = AVSpeechSynthesizer()
    private let voice: AVSpeechSynthesisVoice? = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language == "en-US" }
        .max { $0.quality.rawValue < $1.quality.rawValue }
        ?? AVSpeechSynthesisVoice(language: "en-US")

    func speak(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        // Un poco más lento de lo normal: es para aprender.
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        synthesizer.speak(utterance)
    }
}

/// Opción "Guardar para repasar" del menú al mantener pulsada una frase, en el chat en vivo y
/// en las conversaciones guardadas. Si ya está guardada, lo indica (desactivada).
struct StudySaveButton: View {
    let studyStore: StudyStore
    let exchange: ConversationExchange

    var body: some View {
        if studyStore.contains(exchange) {
            Label("Ya está en Repaso", systemImage: "checkmark")
        } else {
            Button {
                studyStore.add(exchange)
            } label: {
                Label("Guardar para repasar", systemImage: "graduationcap")
            }
        }
    }
}
