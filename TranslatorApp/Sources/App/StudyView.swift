import AVFoundation
import SwiftUI
import UIKit

/// Pantalla "Repaso" (paso 12 de docs/MEJORAS.md): las frases guardadas para aprender idiomas,
/// con **una sección por idioma** (Inglés, Chino…), que se crea sola al guardar la primera frase
/// de ese idioma (petición del usuario, 23/10/2026). Dentro de cada una, cuántas tocan hoy, el
/// repaso hablado y la lista. Lista nativa, como las otras pantallas de utilidad.
struct StudyView: View {
    let store: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State private var isAdding = false
    /// El idioma principal: el Repaso enseña siempre en él (ver `StudyStore.localize(to:)`).
    @AppStorage(ConversationLanguage.mineStorageKey) private var mineID = ""

    var body: some View {
        NavigationStack {
            Group {
                if store.cards.isEmpty {
                    ContentUnavailableView(
                        "Sin frases para repasar",
                        systemImage: "graduationcap",
                        description: Text(
                            "Mantén pulsada una frase del chat o de una conversación guardada y elige «Guardar para repasar», o añade a mano con + las palabras que sabes escribir pero no pronunciar. Cada idioma tendrá su sección."
                        )
                    )
                } else {
                    List {
                        if store.isLocalizing {
                            Label("Pasando tus frases al \(ConversationLanguage.mine.name)…", systemImage: "globe")
                                .foregroundStyle(.secondary)
                        }
                        Section {
                            ForEach(store.sections) { section in
                                NavigationLink(value: section.language.languageCode) {
                                    sectionRow(section)
                                }
                            }
                        } footer: {
                            Text("Una sección por idioma: cada frase va a la de su idioma al guardarla.")
                        }
                    }
                }
            }
            .navigationTitle("Repaso")
            // Al abrir y al cambiar de idioma principal: los significados, a ese idioma.
            .task(id: mineID) {
                await store.localize(to: .mine)
            }
            .navigationDestination(for: String.self) { languageCode in
                StudyLanguageView(store: store, languageCode: languageCode)
            }
            .navigationDestination(for: StudyCardLink.self) { link in
                StudyCardDetailView(store: store, cardID: link.id)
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
                AddStudyCardView(store: store, language: nil)
            }
        }
    }

    private func sectionRow(_ section: StudyStore.LanguageSection) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(section.language.name.prefix(1).uppercased() + section.language.name.dropFirst())
                    .font(.system(size: 17, weight: .semibold))
                Text(section.cards.count == 1 ? String(localized: "1 frase") : String(localized: "\(section.cards.count) frases"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if section.dueCount > 0 {
                Text("\(section.dueCount) hoy")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    static func progressText(for card: StudyCard) -> String {
        let level = String(localized: "Nivel \(card.level) de \(StudyStore.intervals.count - 1)")
        if card.dueAt <= .now {
            return String(localized: "\(level) · para repasar hoy")
        }
        return String(localized: "\(level) · próximo repaso: \(card.dueAt.formatted(.dateTime.day().month(.abbreviated)))")
    }
}

// MARK: - Sección de un idioma

/// Abrir una frase. Un tipo propio y no su `UUID`: la lista de la sección tiene selección múltiple
/// por `UUID` ("Seleccionar"), y con el mismo tipo iOS tomaba el toque como selección y no abría
/// la frase (no se podía ver la explicación ni la pronunciación, 26/10/2026). Igual que en
/// Conversaciones, donde se navega con la conversación entera.
private struct StudyCardLink: Hashable {
    let id: UUID
}

/// Lo que antes era toda la pantalla de Repaso, para un idioma: repasar las que tocan hoy y la
/// lista de sus frases.
private struct StudyLanguageView: View {
    let store: StudyStore
    let languageCode: String
    @State private var isReviewing = false
    @State private var isAdding = false
    /// Modo "Seleccionar": marcar varias frases y eliminarlas a la vez (como en Conversaciones).
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<UUID>()
    @State private var confirmingBulkDelete = false

    private var isSelecting: Bool { editMode.isEditing }

    private var section: StudyStore.LanguageSection? {
        store.section(for: languageCode)
    }

    var body: some View {
        Group {
            if let section {
                // Con `selection`, en modo edición cada fila muestra su casilla y tocarla la marca
                // en vez de abrir la frase.
                List(selection: $selection) {
                    Section {
                        Button {
                            isReviewing = true
                        } label: {
                            Label(Self.reviewButtonTitle(section.dueCount), systemImage: "play.fill")
                                .font(.system(size: 17, weight: .semibold))
                        }
                        .disabled(section.dueCount == 0 || isSelecting)
                    } footer: {
                        Text("Di cada frase en \(section.language.name): el iPhone te escucha y te dice si está bien. A la primera, el siguiente repaso se aleja (1, 3, 7, 14 y 30 días); si necesitas reintentos o ayuda, vuelve mañana.")
                    }

                    Section("Todas (\(section.cards.count))") {
                        ForEach(section.cards) { card in
                            NavigationLink(value: StudyCardLink(id: card.id)) {
                                row(for: card)
                            }
                        }
                        .onDelete { offsets in
                            let ids = offsets.map { section.cards[$0].id }
                            ids.forEach { store.delete($0) }
                        }
                    }
                }
                .navigationTitle(section.language.name.prefix(1).uppercased() + section.language.name.dropFirst())
                .environment(\.editMode, $editMode)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if !isSelecting {
                            Button {
                                isAdding = true
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel("Añadir palabra o frase en \(section.language.name)")
                        }
                        Button(isSelecting ? String(localized: "Cancelar") : String(localized: "Seleccionar")) {
                            withAnimation {
                                editMode = isSelecting ? .inactive : .active
                                selection.removeAll()
                            }
                        }
                    }
                    if isSelecting {
                        ToolbarItemGroup(placement: .bottomBar) {
                            let allIDs = Set(section.cards.map(\.id))
                            let allSelected = !allIDs.isEmpty && allIDs.isSubset(of: selection)
                            Button(allSelected ? String(localized: "Deseleccionar todo") : String(localized: "Seleccionar todo")) {
                                selection = allSelected ? [] : allIDs
                            }
                            Spacer()
                            Button(role: .destructive) {
                                confirmingBulkDelete = true
                            } label: {
                                Text(selection.isEmpty ? String(localized: "Eliminar") : String(localized: "Eliminar (\(selection.count))"))
                            }
                            .disabled(selection.isEmpty)
                        }
                    }
                }
                // Confirmación: se pierde también su progreso y su explicación, sin deshacer.
                .confirmationDialog(
                    selection.count == 1 ? String(localized: "¿Eliminar 1 frase?") : String(localized: "¿Eliminar \(selection.count) frases?"),
                    isPresented: $confirmingBulkDelete,
                    titleVisibility: .visible
                ) {
                    Button("Eliminar", role: .destructive) {
                        store.delete(selection)
                        selection.removeAll()
                        withAnimation { editMode = .inactive }
                    }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("Se pierde también su progreso de repaso. No se puede deshacer.")
                }
                .sheet(isPresented: $isAdding) {
                    AddStudyCardView(store: store, language: section.language)
                }
                .fullScreenCover(isPresented: $isReviewing) {
                    // Se le pasan las que tocan AHORA: la sesión trabaja sobre esa lista aunque
                    // cambien las fechas al ir respondiendo.
                    StudyReviewView(store: store, cards: section.dueCards)
                }
            } else {
                // Se borró la última frase de este idioma.
                ContentUnavailableView("Sin frases", systemImage: "graduationcap")
            }
        }
    }

    private static func reviewButtonTitle(_ dueCount: Int) -> String {
        switch dueCount {
        case 0: String(localized: "Nada que repasar hoy")
        case 1: String(localized: "Repasar 1 frase")
        case let count: String(localized: "Repasar \(count) frases")
        }
    }

    private func row(for card: StudyCard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.foreign)
                .font(.system(size: 16, weight: .semibold))
            Text(card.meaning)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            Text(StudyView.progressText(for: card))
                .font(.system(size: 12))
                .foregroundStyle(card.dueAt <= .now ? Color.orange : Color.secondary)
        }
        .padding(.vertical, 2)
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
                Section(card.language.name.prefix(1).uppercased() + card.language.name.dropFirst()) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(card.foreign)
                            .font(.system(size: 20, weight: .semibold))
                            .textSelection(.enabled)
                        Spacer()
                        PronounceButton(text: card.foreign, language: card.language)
                    }
                }
                Section(card.meaningLanguage.name.prefix(1).uppercased() + card.meaningLanguage.name.dropFirst()) {
                    Text(card.meaning)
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
                    Text(card.timesReviewed == 1 ? String(localized: "Repasada 1 vez") : String(localized: "Repasada \(card.timesReviewed) veces"))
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
                    StudyExplanationView(stored: explanation, language: card.language)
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
                        Label(card.explanation == nil ? String(localized: "Explicar con IA") : String(localized: "Volver a explicar"), systemImage: String(localized: "sparkles"))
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
            // Con la frase completa si es una parte: explica el sentido que tiene ahí.
            let explanation = try await ConversationAssistant.explain(
                card.foreign,
                meaning: card.meaning,
                language: card.language,
                explainIn: card.meaningLanguage,
                context: card.context
            )
            store.setExplanation(explanation, for: card.id)
        } catch {
            errorMessage = String(localized: "No se pudo explicar: \(error.localizedDescription)")
        }
    }
}

// MARK: - Repaso hablado

/// Una frase cada vez: se ve en español y hay que DECIRLA en su idioma (mantener pulsado el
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
            .navigationTitle(queue.isEmpty ? String(localized: "Repaso") : String(localized: "Quedan \(queue.count)"))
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
                Text("Dilo en \(card.language.name)")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                Text(card.meaning)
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
                Text(practice.heardText.isEmpty ? String(localized: "Te escucho…") : practice.heardText)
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
                    score.isCorrect ? String(localized: "¡Muy bien!") : String(localized: "Casi. Revisa las palabras en rojo e inténtalo otra vez."),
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
                    PronounceButton(text: card.foreign, language: card.language)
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
                Text(card.foreign)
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
            StudyExplanationView(stored: explanation, language: card.language)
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
                result += AttributedString(score.separator)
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
                        startListening(card)
                    }
                    .onEnded { _ in
                        guard isHolding else { return }
                        isHolding = false
                        Task { await check(card) }
                    }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: isHolding)
            .accessibilityLabel("Decir la frase en \(card.language.name)")
            .accessibilityHint("Mantén pulsado mientras hablas y suelta para comprobar.")

            Text(isHolding ? String(localized: "Suelta para comprobar") : (attempts == 0 ? String(localized: "Mantén pulsado y dilo") : String(localized: "Mantén pulsado para reintentar")))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }

    private func helpButtons(for card: StudyCard) -> some View {
        HStack(spacing: 24) {
            Button {
                usedHelp = true
                Pronunciation.shared.speak(card.foreign, language: card.language)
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

    private func startListening(_ card: StudyCard) {
        errorMessage = nil
        Task {
            do {
                try await practice.start(language: card.language)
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
            errorMessage = String(localized: "No te he oído. Mantén pulsado mientras hablas.")
            return
        }
        attempts += 1
        lastHeard = said
        score = PracticeScoring.score(target: card.foreign, heard: heard.words, heardText: said, language: card.language)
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

/// Botones de altavoz: escuchar la frase en su idioma a velocidad normal y despacio (🐢), con
/// la mejor voz instalada.
struct PronounceButton: View {
    let text: String
    let language: ConversationLanguage

    var body: some View {
        // Sin voz en ese idioma (tagalo), sin botones.
        if language.hasVoice {
            buttons
        }
    }

    private var buttons: some View {
        HStack(spacing: 18) {
            Button {
                Pronunciation.shared.speak(text, language: language)
            } label: {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 18))
            }
            .accessibilityLabel("Escuchar pronunciación")
            Button {
                Pronunciation.shared.speak(text, language: language, slow: true)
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

    /// Con la voz de ese idioma (la misma elección que la traducción en vivo, en caché: recorrer
    /// las voces instaladas es lento).
    /// `slow`: a la mitad de velocidad, para oír bien cada sonido de una palabra difícil.
    func speak(_ text: String, language: ConversationLanguage, slow: Bool = false) {
        guard language.hasVoice else { return }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = OnDeviceEngine.cachedVoice(identifier: language.identifier)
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

    /// Va a la sección del idioma de la frase (se crea sola si es la primera).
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
        if let onSavePart {
            Button(action: onSavePart) {
                Label("Guardar una parte…", systemImage: "text.word.spacing")
            }
        }
    }
}

// MARK: - Añadir a mano

/// Añadir una palabra o frase escribiéndola: para las que el usuario sabe escribir pero no
/// pronunciar. El significado se puede dejar vacío (se traduce solo). La explicación con Apple
/// Intelligence se pide en la tarjeta, con "Explicar con IA".
/// Desde la sección de un idioma, va a ese; desde la pantalla general, se elige el idioma.
private struct AddStudyCardView: View {
    let store: StudyStore
    /// `nil`: se elige aquí, entre todos los que soporta el iPhone.
    let fixedLanguage: ConversationLanguage?
    @Environment(\.dismiss) private var dismiss
    /// Lo que escribe (o dicta) el usuario, en el idioma elegido en "Escribo en".
    @State private var text = ""
    /// El otro lado, opcional: si se deja vacío, se usa la traducción automática.
    @State private var other = ""
    /// "Escribo en": `true` = en el idioma del usuario ("hola, ¿qué tal?") para saber cómo se dice
    /// en el que aprende; `false` = en el que aprende, para saber qué significa. Petición del
    /// usuario (01/11/2026): antes solo se podía escribir en el que se aprende.
    /// Por defecto en el idioma principal: lo normal es escribir lo que se quiere aprender a decir
    /// (con el idioma que se aprende por defecto, "hola" se tomaba por chino y se leía con voz
    /// china, 01/11/2026).
    @State private var writesInMine = true
    /// Traducción automática de lo escrito, al otro lado (se ve mientras se escribe).
    @State private var translated = ""
    @State private var isTranslating = false
    @State private var chosenLanguage: ConversationLanguage
    /// Todos los idiomas que soporta el iPhone (`ConversationLanguage.available(pairedWith:)`,
    /// tarda: se carga al abrir). Antes solo se ofrecían los que ya tenían frases, el de la
    /// conversación y el inglés, y no se podía añadir la primera frase en italiano (26/10/2026).
    @State private var allLanguages: [ConversationLanguage] = []
    /// Dictar la palabra en vez de escribirla (petición del usuario, 26/10/2026): el mismo
    /// reconocedor que el repaso hablado, en el idioma en que se escribe.
    @State private var practice = SpeechPractice()
    @State private var isDictating = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var focusedOnText: Bool

    init(store: StudyStore, language: ConversationLanguage?) {
        self.store = store
        fixedLanguage = language
        _chosenLanguage = State(initialValue: language ?? .current)
    }

    /// El que se aprende.
    private var language: ConversationLanguage { fixedLanguage ?? chosenLanguage }
    private var mine: ConversationLanguage { .mine }
    /// En el que se escribe (y se dicta).
    private var inputLanguage: ConversationLanguage { writesInMine ? mine : language }
    /// El del otro lado.
    private var outputLanguage: ConversationLanguage { writesInMine ? language : mine }

    /// Para elegir, uno por idioma (sin región: "Italiano", no "Italiano (Italia)" y "Italiano
    /// (Suiza)"): primero el elegido (no puede quedar fuera por repetido), luego los que ya tienen
    /// sección y después el resto, por nombre.
    private var languageOptions: [ConversationLanguage] {
        var seen = Set<String>()
        let first = ([chosenLanguage] + store.sections.map(\.language) + [.english]).filter {
            seen.insert($0.languageCode).inserted
        }
        let rest = allLanguages
            .filter { seen.insert($0.languageCode).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return first + rest
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedOther: String {
        other.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Lo que se va a aprender (en `language`) y su significado (en el del usuario), con lo
    /// escrito, lo corregido a mano o la traducción automática.
    private var foreignText: String {
        writesInMine ? (trimmedOther.isEmpty ? translated : trimmedOther) : trimmedText
    }

    private var meaningText: String {
        writesInMine ? trimmedText : (trimmedOther.isEmpty ? translated : trimmedOther)
    }

    private static func capitalized(_ name: String) -> String {
        name.prefix(1).uppercased() + name.dropFirst()
    }

    var body: some View {
        NavigationStack {
            Form {
                if fixedLanguage == nil {
                    // Lista larga: en su propia pantalla, no en un menú.
                    Picker("Idioma que aprendes", selection: $chosenLanguage) {
                        ForEach(languageOptions) { option in
                            Text(Self.capitalized(option.name)).tag(option)
                        }
                    }
                    .pickerStyle(.navigationLink)
                }
                Section {
                    Picker("Escribo en", selection: $writesInMine) {
                        Text(Self.capitalized(language.name)).tag(false)
                        Text(Self.capitalized(mine.name)).tag(true)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Escribo en")
                } footer: {
                    Text(writesInMine
                         ? String(localized: "Escribe en \(mine.name) lo que quieres aprender a decir: te dice cómo se dice en \(language.name).")
                         : String(localized: "Escribe en \(language.name) lo que quieres aprender: te dice qué significa."))
                }
                Section {
                    HStack {
                        TextField("Palabra o frase en \(inputLanguage.name)", text: $text)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedOnText)
                            .disabled(isDictating)
                        Button(action: toggleDictation) {
                            Image(systemName: isDictating ? "stop.circle.fill" : "mic.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(isDictating ? Color.red : Color.accentColor)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(isDictating ? String(localized: "Terminar de dictar") : String(localized: "Decirla en voz alta"))
                    }
                    if isDictating {
                        Label("Te escucho en \(inputLanguage.name)… pulsa ⏹ al terminar", systemImage: "waveform")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Escríbela, o pulsa el micrófono, dila en voz alta y vuelve a pulsar.")
                }
                if !trimmedText.isEmpty {
                    Section {
                        // Lo que se va a aprender, con su pronunciación.
                        HStack(alignment: .firstTextBaseline) {
                            if isTranslating && foreignText.isEmpty {
                                ProgressView()
                            } else {
                                Text(foreignText.isEmpty ? "—" : foreignText)
                                    .font(.system(size: 18, weight: .semibold))
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            if !foreignText.isEmpty {
                                PronounceButton(text: foreignText, language: language)
                            }
                        }
                        if !writesInMine {
                            Text(meaningText.isEmpty ? (isTranslating ? String(localized: "Traduciendo…") : "—") : meaningText)
                                .foregroundStyle(.secondary)
                        }
                        TextField(
                            writesInMine
                                ? String(localized: "Corregir en \(language.name) (opcional)")
                                : String(localized: "Corregir el significado en \(mine.name) (opcional)"),
                            text: $other
                        )
                    } header: {
                        Text(writesInMine ? String(localized: "En \(language.name)") : String(localized: "Vas a aprender"))
                    } footer: {
                        Text("Se traduce solo; si no te convence, corrígelo. En la frase guardada, «Explicar con IA» te explica cada palabra y cómo se pronuncia.")
                    }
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
                            .disabled(trimmedText.isEmpty || isDictating)
                    }
                }
            }
            .onAppear { focusedOnText = true }
            // Lo que va entendiendo, en el campo mientras se dicta.
            .onChange(of: practice.heardText) { _, heard in
                if isDictating && !heard.isEmpty {
                    text = heard
                }
            }
            // Al cambiar en qué se escribe, lo escrito ya no vale para el otro lado.
            .onChange(of: writesInMine) {
                other = ""
            }
            .onDisappear {
                if isDictating {
                    practice.cancel()
                    AudioSessionConfigurator.deactivate()
                }
            }
            .task {
                if fixedLanguage == nil {
                    allLanguages = await ConversationLanguage.available(pairedWith: .mine)
                }
            }
            // Traducción automática al otro lado, medio segundo después de dejar de escribir.
            .task(id: "\(trimmedText)|\(writesInMine)|\(language.identifier)") {
                await translateInput()
            }
        }
    }

    private func translateInput() async {
        let input = trimmedText
        translated = ""
        guard !input.isEmpty, !isDictating else { return }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        isTranslating = true
        defer { isTranslating = false }
        let result = try? await TranslationBridge.translate(
            input,
            direction: writesInMine ? .mineToOther : .otherToMine,
            language: language,
            mine: mine
        )
        guard !Task.isCancelled, input == trimmedText else { return }
        translated = result ?? ""
    }

    /// Pulsar: empieza a escuchar. Pulsar otra vez: espera el resultado definitivo y lo deja en el
    /// campo (sin el punto final que pone el reconocedor), para revisarlo antes de guardar.
    private func toggleDictation() {
        errorMessage = nil
        if !isDictating {
            focusedOnText = false
            isDictating = true
            Task {
                do {
                    try await practice.start(language: inputLanguage)
                } catch {
                    errorMessage = error.localizedDescription
                    isDictating = false
                }
            }
        } else {
            isDictating = false
            Task {
                let heard = await practice.finish()
                AudioSessionConfigurator.deactivate()
                let said = heard.text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".。")))
                if said.isEmpty {
                    errorMessage = String(localized: "No te he oído. Pulsa el micrófono y dilo.")
                } else {
                    text = said
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        // Escribiendo en el idioma del usuario hace falta la traducción al que se aprende: es lo
        // que se va a practicar. Si aún no ha llegado, se pide ya.
        if writesInMine && foreignText.isEmpty {
            await translateInputNow()
        }
        guard !foreignText.isEmpty else {
            errorMessage = String(localized: "No se pudo traducir al \(language.name). Escríbelo tú en «Corregir», o descarga el idioma.")
            return
        }
        if let error = await StudyCardSaver.save(
            foreignText,
            meaning: meaningText,
            language: language,
            context: nil,
            store: store
        ) {
            errorMessage = error
        } else {
            dismiss()
        }
    }

    private func translateInputNow() async {
        translated = (try? await TranslationBridge.translate(
            trimmedText,
            direction: writesInMine ? .mineToOther : .otherToMine,
            language: language,
            mine: mine
        )) ?? ""
    }
}

// MARK: - Guardar con traducción y explicación

/// Lo común a "Añadir palabra" y "Guardar una parte…": traducir si no hay significado y guardar
/// la tarjeta en la sección de su idioma. La explicación con Apple Intelligence ya NO se pide al
/// guardar (gastaba batería en cada frase guardada, 26/10/2026): solo con "Explicar con IA".
@MainActor
enum StudyCardSaver {
    /// Devuelve un mensaje de error, o `nil` si se guardó.
    static func save(
        _ text: String,
        meaning: String,
        language: ConversationLanguage,
        context: String?,
        store: StudyStore
    ) async -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        if meaning.isEmpty {
            // Si es el idioma de la conversación, el mismo traductor que en vivo (la vista que lo
            // aloja sigue montada debajo de estas pantallas); si no, una sesión propia (iOS 26).
            meaning = (try? await TranslationBridge.translate(text, direction: .otherToMine, language: language)) ?? ""
        }
        guard !meaning.isEmpty else {
            return String(localized: "No se pudo traducir. Escribe tú el significado.")
        }
        guard store.addManual(foreign: text, meaning: meaning, language: language, context: context) != nil else {
            return String(localized: "Eso ya está en tu Repaso.")
        }
        return nil
    }
}
