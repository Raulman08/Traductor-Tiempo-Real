import AVFoundation
import SwiftUI
import UIKit

/// Pantalla "Repaso" (paso 12 de docs/MEJORAS.md): las frases guardadas para aprender inglés,
/// cuántas tocan hoy y el acceso al repaso hablado. Lista nativa, como las otras pantallas
/// de utilidad (`SavedConversationsView`, `GlossaryView`).
struct StudyView: View {
    let store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State private var isReviewing = false
    @State private var isAdding = false

    var body: some View {
        NavigationStack {
            Group {
                if store.cards.isEmpty {
                    ContentUnavailableView(
                        "Sin frases para repasar",
                        systemImage: "graduationcap",
                        description: Text(
                            "Mantén pulsada una frase del chat o de una conversación guardada y elige «Guardar para repasar», o añade a mano con + las palabras que sabes escribir pero no pronunciar."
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
                            .disabled(store.dueCount == 0)
                        } footer: {
                            Text("Di cada frase en inglés: el iPhone te escucha y te dice si está bien. A la primera, el siguiente repaso se aleja (1, 3, 7, 14 y 30 días); si necesitas reintentos o ayuda, vuelve mañana.")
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
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isAdding = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Añadir palabra o frase")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
            }
            .sheet(isPresented: $isAdding) {
                AddStudyCardView(store: store)
            }
            .fullScreenCover(isPresented: $isReviewing) {
                // Se le pasan las que tocan AHORA: la sesión trabaja sobre esa lista aunque
                // cambien las fechas al ir respondiendo.
                StudyReviewView(store: store, cards: store.dueCards)
            }
        }
    }

    private var reviewButtonTitle: String {
        switch store.dueCount {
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
                if let context = card.context {
                    Section("En la frase") {
                        Text(context)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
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

// MARK: - Repaso hablado

/// Una frase cada vez: se ve en español y hay que DECIRLA en inglés (mantener pulsado el
/// micrófono). El iPhone la escucha y la compara con la correcta: si está bien, a la siguiente;
/// si no, marca qué palabras faltan y se puede reintentar hasta decirla bien, escucharla o pedir
/// una pista. Petición del usuario (22/10/2026), sustituye a "La sabía / No la sabía".
private struct StudyReviewView: View {
    let store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State private var queue: [StudyCard]
    @State private var practice = SpeechPractice()
    @State private var isHolding = false
    @State private var isChecking = false
    @State private var score: PracticeScoring.Score?
    @State private var lastHeard = ""
    @State private var attempts = 0
    /// Escuchó la frase o pidió pista: aunque luego la diga bien, no cuenta como "a la primera".
    @State private var usedHelp = false
    @State private var showHint = false
    @State private var errorMessage: String?
    @State private var completed = 0
    @State private var firstTryCount = 0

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
        .onDisappear {
            practice.cancel()
            AudioSessionConfigurator.deactivate()
        }
    }

    // MARK: Tarjeta

    private func cardView(_ card: StudyCard) -> some View {
        VStack(spacing: 24) {
            VStack(spacing: 10) {
                Text("Dilo en inglés")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                Text(card.spanish)
                    .font(.system(size: 26, weight: .semibold))
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 12)

            feedback(for: card)

            Spacer()

            if score?.isCorrect == true {
                Button {
                    next(card)
                } label: {
                    Text("Siguiente")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.large)
            } else {
                micButton(for: card)
                helpButtons(for: card)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 1.0), value: score?.isCorrect)
        .animation(.spring(response: 0.35, dampingFraction: 1.0), value: showHint)
    }

    /// Lo que va entendiendo mientras se habla, y al soltar el resultado: la frase correcta con
    /// las palabras bien dichas en verde, las que faltan en rojo (ocultas si no se ha pedido
    /// pista) y las de pronunciación dudosa en naranja.
    @ViewBuilder
    private func feedback(for card: StudyCard) -> some View {
        VStack(spacing: 14) {
            if practice.isListening {
                Text(practice.heardText.isEmpty ? "Te escucho…" : practice.heardText)
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else if isChecking {
                ProgressView()
            } else if let score {
                Text(coloredSentence(score))
                    .font(.system(size: 22, weight: .semibold))
                    .multilineTextAlignment(.center)
                Label(
                    score.isCorrect ? "¡Muy bien!" : "Casi. Revisa las palabras en rojo e inténtalo otra vez.",
                    systemImage: score.isCorrect ? "checkmark.circle.fill" : "arrow.clockwise.circle"
                )
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(score.isCorrect ? .green : .red)
                if !score.unclear.isEmpty {
                    Label("Pronunciación mejorable en las palabras en naranja", systemImage: "waveform.badge.exclamationmark")
                        .font(.system(size: 13))
                        .foregroundStyle(.orange)
                }
                if !lastHeard.isEmpty {
                    Text("Has dicho: «\(lastHeard)»")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                if score.isCorrect {
                    PronounceButton(text: card.english)
                    // La frase de donde salió, solo al acertar (antes desvelaría la respuesta).
                    if let context = card.context {
                        Text("En la frase: «\(context)»")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    explanation(for: card)
                }
            } else if showHint {
                Text(card.english)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.tint)
                    .multilineTextAlignment(.center)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func explanation(for card: StudyCard) -> some View {
        if let explanation = store.cards.first(where: { $0.id == card.id })?.explanation {
            Text(explanation)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func coloredSentence(_ score: PracticeScoring.Score) -> AttributedString {
        var result = AttributedString()
        for (index, token) in score.tokens.enumerated() {
            let isMatched = score.matched.contains(index)
            // Sin pista, las palabras que faltan no se desvelan: así el reintento sigue siendo
            // recordar, no leer.
            var piece = AttributedString(isMatched || showHint ? token : String(repeating: "•", count: max(3, token.count)))
            if !isMatched {
                piece.foregroundColor = .red
            } else if score.unclear.contains(index) {
                piece.foregroundColor = .orange
                piece.underlineStyle = .single
            } else {
                piece.foregroundColor = .green
            }
            result += piece
            if index < score.tokens.count - 1 {
                result += AttributedString(" ")
            }
        }
        return result
    }

    // MARK: Micrófono y ayudas

    private func micButton(for card: StudyCard) -> some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(isHolding ? Color.accentColor : Color(.secondarySystemFill))
                    .frame(width: 84, height: 84)
                Image(systemName: isHolding ? "waveform" : "mic.fill")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(isHolding ? Color.white : Color.primary)
            }
            .scaleEffect(isHolding ? 1.08 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 1.0), value: isHolding)
            .contentShape(Circle())
            // Pulsar y soltar por separado (un `Button` solo avisa al soltar).
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isHolding, !isChecking else { return }
                        isHolding = true
                        startListening()
                    }
                    .onEnded { _ in
                        guard isHolding else { return }
                        isHolding = false
                        Task { await check(card) }
                    }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: isHolding)
            .accessibilityLabel("Decir la frase en inglés")
            .accessibilityHint("Mantén pulsado mientras hablas y suelta para comprobar.")

            Text(isHolding ? "Suelta para comprobar" : (attempts == 0 ? "Mantén pulsado y dilo" : "Mantén pulsado para reintentar"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func helpButtons(for card: StudyCard) -> some View {
        HStack(spacing: 24) {
            Button {
                usedHelp = true
                Pronunciation.shared.speak(card.english)
            } label: {
                Label("Escuchar", systemImage: "speaker.wave.2")
            }
            Button {
                usedHelp = true
                showHint = true
            } label: {
                Label("Pista", systemImage: "lightbulb")
            }
            .disabled(showHint)
            Button {
                skip(card)
            } label: {
                Label("Saltar", systemImage: "forward")
            }
        }
        .font(.system(size: 14, weight: .medium))
        .buttonStyle(.borderless)
        .padding(.top, 4)
    }

    // MARK: Lógica

    private func startListening() {
        errorMessage = nil
        Task {
            do {
                try await practice.start()
            } catch {
                errorMessage = error.localizedDescription
                isHolding = false
            }
        }
    }

    private func check(_ card: StudyCard) async {
        isChecking = true
        defer { isChecking = false }
        let heard = await practice.finish()
        let said = heard.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else {
            errorMessage = "No te he oído. Mantén pulsado mientras hablas."
            return
        }
        attempts += 1
        lastHeard = said
        score = PracticeScoring.score(target: card.english, heard: heard.words, heardText: said)
    }

    private func next(_ card: StudyCard) {
        let firstTry = attempts == 1 && !usedHelp
        store.review(card.id, result: firstTry ? .firstTry : .afterRetries)
        completed += 1
        if firstTry { firstTryCount += 1 }
        queue.removeFirst()
        resetForNextCard()
    }

    /// Saltada: vuelve a empezar y se pregunta otra vez al final de esta sesión.
    private func skip(_ card: StudyCard) {
        store.review(card.id, result: .skipped)
        var remaining = queue
        remaining.removeFirst()
        remaining.append(card)
        queue = remaining
        resetForNextCard()
    }

    private func resetForNextCard() {
        score = nil
        lastHeard = ""
        attempts = 0
        usedHelp = false
        showHint = false
        errorMessage = nil
    }

    private var finishedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)
            Text("¡Repaso terminado!")
                .font(.system(size: 24, weight: .semibold))
            Text("\(completed) frases dichas bien · \(firstTryCount) a la primera")
                .foregroundStyle(.secondary)
            Button("Cerrar") { dismiss() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
        }
    }
}

// MARK: - Pronunciación

/// Botones de altavoz: escuchar la frase en inglés a velocidad normal y despacio (🐢), con la
/// mejor voz instalada.
struct PronounceButton: View {
    let text: String

    var body: some View {
        HStack(spacing: 18) {
            Button {
                Pronunciation.shared.speak(text)
            } label: {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 18))
            }
            .accessibilityLabel("Escuchar pronunciación")
            Button {
                Pronunciation.shared.speak(text, slow: true)
            } label: {
                Image(systemName: "tortoise.fill")
                    .font(.system(size: 18))
            }
            .accessibilityLabel("Escuchar despacio")
        }
        .buttonStyle(.borderless)
    }
}

/// Un único sintetizador para toda la pantalla de repaso (uno por botón cortaría la voz al
/// redibujar). `speak(_:)` reproduce por la salida normal del sistema; no usa el motor de audio
/// de la traducción en vivo.
@MainActor
final class Pronunciation {
    static let shared = Pronunciation()
    private let synthesizer = AVSpeechSynthesizer()
    /// La misma voz inglesa que "Responder hablando", ya elegida al abrir la app (recorrer las
    /// voces instaladas es lento).
    // En inglés siempre: el Repaso es para aprender inglés, sea cual sea el idioma elegido.
    private let voice = OnDeviceEngine.cachedVoice(identifier: ForeignLanguage.english.identifier)

    /// `slow`: a la mitad de velocidad, para oír bien cada sonido de una palabra difícil.
    func speak(_ text: String, slow: Bool = false) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        // Normal: un poco más lento de lo habitual, porque es para aprender.
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (slow ? 0.5 : 0.9)
        synthesizer.speak(utterance)
    }
}

/// Opción "Guardar para repasar" del menú al mantener pulsada una frase, en el chat en vivo y
/// en las conversaciones guardadas. Si ya está guardada, lo indica (desactivada).
struct StudySaveButton: View {
    let studyStore: StudyStore
    let exchange: ConversationExchange
    /// Abre "Guardar una parte…" (elegir unas palabras de la frase en vez de la frase entera).
    var onSavePart: (() -> Void)?

    var body: some View {
        // El Repaso es para aprender inglés (se practica con el reconocedor y la voz en inglés):
        // con otros idiomas no se ofrece, hasta que se generalice (docs/MEJORAS.md).
        if exchange.language.isEnglish {
            saveOptions
        }
    }

    @ViewBuilder
    private var saveOptions: some View {
        if studyStore.contains(exchange) {
            Label("Ya está en Repaso", systemImage: "checkmark")
        } else {
            Button {
                studyStore.add(exchange)
            } label: {
                Label("Guardar para repasar", systemImage: "graduationcap")
            }
        }
        if let onSavePart {
            Button(action: onSavePart) {
                Label("Guardar una parte…", systemImage: "text.word.spacing")
            }
        }
    }
}

// MARK: - Añadir a mano

/// Añadir una palabra o frase escribiéndola: para las que el usuario sabe escribir pero no
/// pronunciar. El significado se puede dejar vacío (se traduce solo) y, si hay Apple
/// Intelligence, al guardar se genera la explicación con significado, ejemplo y pronunciación.
private struct AddStudyCardView: View {
    let store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State private var english = ""
    @State private var spanish = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var focusedOnEnglish: Bool

    private var trimmedEnglish: String {
        english.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Palabra o frase en inglés", text: $english)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedOnEnglish)
                    if !trimmedEnglish.isEmpty {
                        HStack {
                            Text("Escuchar")
                                .foregroundStyle(.secondary)
                            Spacer()
                            PronounceButton(text: trimmedEnglish)
                        }
                    }
                } footer: {
                    Text("Escríbela como se escribe: luego la practicarás diciéndola en voz alta.")
                }
                Section {
                    TextField("Significado en español (opcional)", text: $spanish)
                } footer: {
                    Text("Si lo dejas vacío se traduce solo. Con Apple Intelligence, al guardar se añade una explicación con significado, ejemplo y cómo se pronuncia.")
                }
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Añadir palabra")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Guardar") { Task { await save() } }
                            .disabled(trimmedEnglish.isEmpty)
                    }
                }
            }
            .onAppear { focusedOnEnglish = true }
        }
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        if let error = await StudyCardSaver.save(english: trimmedEnglish, meaning: spanish, context: nil, store: store) {
            errorMessage = error
        } else {
            dismiss()
        }
    }
}

// MARK: - Guardar con traducción y explicación

/// Lo común a "Añadir palabra" y "Guardar una parte…": traducir si no hay significado, guardar
/// la tarjeta y pedir la explicación a Apple Intelligence en segundo plano.
@MainActor
enum StudyCardSaver {
    /// Devuelve un mensaje de error, o `nil` si se guardó.
    static func save(english: String, meaning: String, context: String?, store: StudyStore) async -> String? {
        let english = english.trimmingCharacters(in: .whitespacesAndNewlines)
        var meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        if meaning.isEmpty {
            // Mismo traductor que la conversación en vivo (la vista que lo aloja sigue montada
            // debajo de estas pantallas).
            meaning = (try? await TranslationBridge.translate(english, direction: .foreignToSpanish, language: .english)) ?? ""
        }
        guard !meaning.isEmpty else {
            return "No se pudo traducir. Escribe tú el significado."
        }
        guard let id = store.addManual(english: english, spanish: meaning, context: context) else {
            return "Eso ya está en tu Repaso."
        }
        if #available(iOS 26.0, *), ConversationAssistant.unavailableReason == nil {
            // En segundo plano: la pantalla se cierra ya y la explicación aparece en la tarjeta
            // en cuanto esté.
            Task {
                if let explanation = try? await ConversationAssistant.explain(
                    english: english,
                    spanish: meaning,
                    context: context
                ) {
                    store.setExplanation(explanation, for: id)
                }
            }
        }
        return nil
    }
}
