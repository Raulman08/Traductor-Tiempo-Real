import SwiftUI

/// Elegir el idioma de la otra persona (el usuario habla siempre español). La lista sale del
/// propio iPhone (`ForeignLanguage.available()`): los idiomas que sabe reconocer, traducir al
/// español y decir en voz alta. Solo se abre con la conversación parada.
struct LanguagePickerView: View {
    @Binding var selectedID: String
    @Environment(\.dismiss) private var dismiss
    @State private var languages: [ForeignLanguage]?
    @State private var query = ""

    private var selected: ForeignLanguage {
        selectedID.isEmpty ? .english : ForeignLanguage(identifier: selectedID)
    }

    private var filtered: [ForeignLanguage] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard let languages else { return [] }
        guard !trimmed.isEmpty else { return languages }
        return languages.filter {
            $0.displayName.localizedStandardContains(trimmed) || $0.identifier.localizedStandardContains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if languages == nil {
                    ProgressView("Buscando idiomas…")
                } else {
                    List {
                        Section {
                            ForEach(filtered) { language in
                                row(language)
                            }
                        } footer: {
                            Text("Tú hablas siempre en español. La primera vez que uses un idioma, el iPhone puede pedirte descargarlo (reconocimiento y traducción); después funciona sin conexión. Para una voz mejor: Ajustes → Accesibilidad → Contenido leído → Voces.")
                        }
                    }
                    .searchable(text: $query, prompt: "Buscar idioma")
                }
            }
            .navigationTitle("Idioma de la otra persona")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .task {
            languages = await ForeignLanguage.available()
        }
    }

    private func row(_ language: ForeignLanguage) -> some View {
        Button {
            selectedID = language == .english ? "" : language.identifier
            dismiss()
        } label: {
            HStack {
                Text(language.displayName)
                    .foregroundStyle(.primary)
                Spacer()
                if language == selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
    }
}
