import SwiftUI

/// Pantalla de utilidad (lista nativa, no la paleta a medida de `ContentView`): el usuario la
/// espera con el aspecto estándar de iOS, no con el tema oscuro/claro del traductor en vivo.
struct SavedConversationsView: View {
    let store: ConversationStore
    @Environment(\.dismiss) private var dismiss
    @State private var renamingConversation: SavedConversation?
    @State private var newName = ""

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
                    List {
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
                ConversationDetailView(store: store, conversation: conversation)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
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
    let conversation: SavedConversation

    var body: some View {
        List {
            // Resumen y preguntas con Apple Intelligence (solo iOS 26+). Arriba del todo: es lo
            // primero que interesa al volver a una conversación larga.
            if #available(iOS 26.0, *) {
                ConversationAssistantSection(store: store, conversation: conversation)
            }
            Section("Conversación") {
                ForEach(conversation.exchanges) { exchange in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(exchange.english)
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                        Text(exchange.spanish)
                            .font(.system(size: 17, weight: .semibold))
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle(conversation.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    SavedConversationsView(store: ConversationStore())
}
