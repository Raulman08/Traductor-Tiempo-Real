import SwiftUI
import UIKit

/// Pantalla de utilidad (lista nativa, no la paleta a medida de `ContentView`): el usuario la
/// espera con el aspecto estándar de iOS, no con el tema oscuro/claro del traductor en vivo.
struct SavedConversationsView: View {
    let store: ConversationStore
    /// Para "Guardar para repasar" desde las frases de una conversación (paso 12).
    let studyStore: StudyStore
    @Environment(\.dismiss) private var dismiss
    @State private var renamingConversation: SavedConversation?
    @State private var newName = ""
    /// Modo "Seleccionar": marcar varias conversaciones y eliminarlas a la vez.
    @State private var editMode: EditMode = .inactive
    @State private var selection = Set<UUID>()
    @State private var confirmingBulkDelete = false
    /// Buscador (paso 13): filtra por nombre, resumen o cualquier frase, en inglés o español.
    @State private var query = ""

    private var isSelecting: Bool { editMode.isEditing }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var visibleConversations: [SavedConversation] {
        trimmedQuery.isEmpty ? store.conversations : store.conversations.filter { $0.matches(trimmedQuery) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.conversations.isEmpty {
                    ContentUnavailableView(
                        "Sin conversaciones guardadas",
                        systemImage: "text.bubble",
                        description: Text("Cada sesión se guarda sola al pulsar Detener.")
                    )
                } else {
                    // Con `selection`, en modo edición cada fila muestra su casilla y tocarla la
                    // marca en vez de abrir la conversación.
                    List(selection: $selection) {
                        if visibleConversations.isEmpty {
                            ContentUnavailableView.search(text: trimmedQuery)
                        }
                        ForEach(visibleConversations) { conversation in
                            NavigationLink(value: conversation) {
                                row(for: conversation)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.delete(conversation.id)
                                } label: {
                                    Label("Eliminar", systemImage: "trash")
                                }
                                Button {
                                    newName = conversation.name
                                    renamingConversation = conversation
                                } label: {
                                    Label("Renombrar", systemImage: "pencil")
                                }
                                .tint(.blue)
                            }
                        }
                    }
                    .searchable(text: $query, prompt: "Buscar palabras o frases")
                }
            }
            .navigationTitle("Conversaciones")
            .navigationDestination(for: SavedConversation.self) { conversation in
                ConversationDetailView(
                    store: store,
                    studyStore: studyStore,
                    conversation: conversation,
                    highlightQuery: trimmedQuery
                )
            }
            .environment(\.editMode, $editMode)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !store.conversations.isEmpty {
                        Button(isSelecting ? String(localized: "Cancelar") : String(localized: "Seleccionar")) {
                            withAnimation {
                                editMode = isSelecting ? .inactive : .active
                                selection.removeAll()
                            }
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
                if isSelecting {
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button(allSelected ? String(localized: "Deseleccionar todo") : String(localized: "Seleccionar todo")) {
                            // Con una búsqueda activa, "todo" son los resultados visibles.
                            selection = allSelected ? [] : Set(visibleConversations.map(\.id))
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
            // Confirmación: se borran también sus resúmenes y no se puede deshacer.
            .confirmationDialog(
                bulkDeleteTitle,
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
                Text("No se puede deshacer.")
            }
            .alert("Renombrar conversación", isPresented: isRenaming) {
                TextField("Nombre", text: $newName)
                Button("Cancelar", role: .cancel) {}
                Button("Guardar") {
                    if let conversation = renamingConversation {
                        store.rename(conversation.id, to: newName)
                    }
                }
            }
        }
    }

    private var allSelected: Bool {
        !visibleConversations.isEmpty && Set(visibleConversations.map(\.id)).isSubset(of: selection)
    }

    private var bulkDeleteTitle: String {
        selection.count == 1
            ? String(localized: "¿Eliminar 1 conversación?")
            : String(localized: "¿Eliminar \(selection.count) conversaciones?")
    }

    private var isRenaming: Binding<Bool> {
        Binding(
            get: { renamingConversation != nil },
            set: { isPresented in
                if !isPresented { renamingConversation = nil }
            }
        )
    }

    private func row(for conversation: SavedConversation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(conversation.name)
                .font(.system(size: 16, weight: .semibold))
            Text(
                (conversation.exchanges.count == 1
                    ? String(localized: "1 frase")
                    : String(localized: "\(conversation.exchanges.count) frases"))
                    + " · " + conversation.createdAt.formatted(date: .abbreviated, time: .shortened)
            )
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            // Buscando: la frase donde aparece, con la coincidencia resaltada.
            if !trimmedQuery.isEmpty, let match = conversation.firstMatchingExchange(trimmedQuery) {
                Text(SearchHighlight.highlight(match.original, query: trimmedQuery))
                    .font(.system(size: 13))
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct ConversationDetailView: View {
    let store: ConversationStore
    let studyStore: StudyStore
    let conversation: SavedConversation
    /// Lo que se estaba buscando al abrirla: se resalta en las frases.
    var highlightQuery = ""
    @State private var pdfURL: URL?
    @State private var isSharingPDF = false
    @State private var editingExchange: ConversationExchange?
    @State private var partialStudyExchange: ConversationExchange?

    /// La versión actual del store (con el resumen si se ha generado después de abrirla), para
    /// exportar.
    private var current: SavedConversation {
        store.conversations.first { $0.id == conversation.id } ?? conversation
    }

    var body: some View {
        List {
            // Resumen y preguntas con Apple Intelligence (solo iOS 26+). Arriba del todo: es lo
            // primero que interesa al volver a una conversación larga.
            if #available(iOS 26.0, *) {
                ConversationAssistantSection(store: store, conversation: current)
            }
            Section("Conversación") {
                // Como en el chat en vivo: lo dicho en pequeño, la traducción debajo; las frases
                // del usuario ("Responder hablando") a la derecha.
                // De `current` (el store), no de `conversation` (copia de cuando se abrió): así
                // las correcciones a mano se ven al momento.
                ForEach(current.exchanges) { exchange in
                    let isMine = exchange.speaker == .me
                    VStack(alignment: isMine ? .trailing : .leading, spacing: 6) {
                        Text(SearchHighlight.highlight(exchange.highlightedOriginal, query: highlightQuery))
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                        Text(SearchHighlight.highlight(exchange.translation, query: highlightQuery))
                            .font(.system(size: 17, weight: .semibold))
                        if !exchange.uncertainWords.isEmpty {
                            UncertainTranslationNote()
                        }
                        if exchange.isEdited {
                            EditedBadge()
                        }
                    }
                    .multilineTextAlignment(isMine ? .trailing : .leading)
                    .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
                    .padding(.vertical, 4)
                    .contextMenu {
                        Button {
                            editingExchange = exchange
                        } label: {
                            Label("Editar frase", systemImage: "pencil")
                        }
                        StudySaveButton(studyStore: studyStore, exchange: exchange) {
                            partialStudyExchange = exchange
                        }
                        Button {
                            UIPasteboard.general.string = exchange.translation
                        } label: {
                            Label("Copiar traducción", systemImage: "doc.on.doc")
                        }
                    }
                }
            }
        }
        .navigationTitle(conversation.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                exportMenu
            }
        }
        .sheet(item: $partialStudyExchange) { exchange in
            PartialStudySaveView(exchange: exchange, store: studyStore)
        }
        .sheet(item: $editingExchange) { exchange in
            EditExchangeView(exchange: exchange) { original, translation in
                store.updateExchange(exchange.id, in: conversation.id, original: original, translation: translation)
            }
        }
        .sheet(isPresented: $isSharingPDF) {
            if let pdfURL {
                ActivityShareSheet(items: [pdfURL])
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }
        }
    }

    /// Compartir como texto (WhatsApp, Notas, correo…) o como PDF con formato (Archivos, Mail…).
    private var exportMenu: some View {
        Menu {
            ShareLink(item: ConversationExport.plainText(for: current)) {
                Label("Compartir como texto", systemImage: "doc.plaintext")
            }
            // El PDF se genera al pulsar, no al abrir la conversación: antes se creaba cada vez
            // que se entraba (y con cada cambio) aunque no se compartiera, y en conversaciones
            // largas se notaba al abrirlas (mejora de rendimiento, 22/10/2026).
            Button {
                pdfURL = try? ConversationExport.makePDF(for: current)
                isSharingPDF = pdfURL != nil
            } label: {
                Label("Compartir como PDF", systemImage: "doc.richtext")
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .accessibilityLabel("Exportar conversación")
    }
}

#Preview {
    SavedConversationsView(store: ConversationStore(), studyStore: StudyStore())
}
