import SwiftUI

/// Pantalla de utilidad para el glosario personal (lista nativa, igual que
/// `SavedConversationsView`, no la paleta a medida del traductor en vivo).
struct GlossaryView: View {
    let store: GlossaryStore
    @Environment(\.dismiss) private var dismiss
    @State private var newTerm = ""
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("Añadir palabra o nombre en inglés", text: $newTerm)
                            .focused($isFieldFocused)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(addTerm)
                        Button("Añadir", action: addTerm)
                            .disabled(newTerm.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } footer: {
                    Text(
                        "Nombres de personas, sitios o palabras de tu trabajo que el traductor "
                            + "reconoce mal. Escríbelos como se escriben en inglés. Se aplican "
                            + "desde la siguiente frase, también con una sesión en marcha."
                    )
                }

                if !store.terms.isEmpty {
                    Section("\(store.terms.count) de \(GlossaryStore.maxTerms)") {
                        ForEach(store.terms, id: \.self) { term in
                            Text(term)
                        }
                        .onDelete(perform: store.delete)
                    }
                }
            }
            .navigationTitle("Glosario")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") { dismiss() }
                }
            }
        }
    }

    private func addTerm() {
        if store.add(newTerm) {
            newTerm = ""
        }
        isFieldFocused = true
    }
}

#Preview {
    GlossaryView(store: GlossaryStore())
}
