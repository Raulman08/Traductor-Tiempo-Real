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

    private var isSelecting: Bool { editMode.isEditing }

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
                        ForEach(store.conversations) { conversation in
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
                }
            }
            .navigationTitle("Conversaciones")
            .navigationDestination(for: SavedConversation.self) { conversation in
                ConversationDetailView(store: store, studyStore: studyStore, conversation: conversation)
            }
            .environment(\.editMode, $editMode)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !store.conversations.isEmpty {
                        Button(isSelecting ? "Cancelar" : "Seleccionar") {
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
                        Button(allSelected ? "Deseleccionar todo" : "Seleccionar todo") {
                            selection = allSelected ? [] : Set(store.conversations.map(\.id))
                        }
                        Spacer()
                        Button(role: .destructive) {
                            confirmingBulkDelete = true
                        } label: {
                            Text(selection.isEmpty ? "Eliminar" : "Eliminar (\(selection.count))")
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
        !store.conversations.isEmpty && selection.count == store.conversations.count
    }

    private var bulkDeleteTitle: String {
        selection.count == 1
            ? "¿Eliminar 1 conversación?"
            : "¿Eliminar \(selection.count) conversaciones?"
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
                "\(conversation.exchanges.count) frase\(conversation.exchanges.count == 1 ? "" : "s") · "
                    + conversation.createdAt.formatted(date: .abbreviated, time: .shortened)
            )
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct ConversationDetailView: View {
    let store: ConversationStore
    let studyStore: StudyStore
    let conversation: SavedConversation

    var body: some View {
        List {
            // Resumen y preguntas con Apple Intelligence (solo iOS 26+). Arriba del todo: es lo
            // primero que interesa al volver a una conversación larga.
            if #available(iOS 26.0, *) {
                ConversationAssistantSection(store: store, conversation: conversation)
            }
            Section("Conversación") {
                // Como en el chat en vivo: lo dicho en pequeño, la traducción debajo; las frases
                // del usuario ("Responder hablando") a la derecha.
                ForEach(conversation.exchanges) { exchange in
                    let isMine = exchange.speaker == .me
                    VStack(alignment: isMine ? .trailing : .leading, spacing: 6) {
                        Text(exchange.highlightedOriginal)
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                        Text(exchange.translation)
                            .font(.system(size: 17, weight: .semibold))
                        if !exchange.uncertainWords.isEmpty {
                            UncertainTranslationNote()
                        }
                    }
                    .multilineTextAlignment(isMine ? .trailing : .leading)
                    .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
                    .padding(.vertical, 4)
                    .contextMenu {
                        StudySaveButton(studyStore: studyStore, exchange: exchange)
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
    }
}

#Preview {
    SavedConversationsView(store: ConversationStore(), studyStore: StudyStore())
}
