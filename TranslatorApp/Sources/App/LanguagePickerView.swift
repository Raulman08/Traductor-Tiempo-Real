import SwiftUI

/// Elegir el idioma de la otra persona (el usuario habla siempre español). La lista sale del
/// propio iPhone (`ForeignLanguage.available()`): los idiomas que sabe reconocer, traducir al
/// español y decir en voz alta. Solo se abre con la conversación parada. Dice cuáles están
/// descargados; al elegir uno que no, abre `LanguageSetupView`, que lo descarga.
struct LanguagePickerView: View {
    @Binding var selectedID: String
    @Environment(\.dismiss) private var dismiss
    @State private var languages: [ForeignLanguage]?
    @State private var query = ""
    /// Si cada idioma está descargado del todo (reconocimiento y traducción); se rellena después
    /// de la lista, idioma a idioma.
    @State private var readiness: [String: Bool] = [:]
    /// Elegido pero sin descargar: se abre la pantalla de descarga.
    @State private var settingUp: ForeignLanguage?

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
                            Text("Tú hablas siempre en español. Al elegir un idioma sin descargar, se descarga aquí mismo; después funciona sin conexión. La traducción también se puede descargar en \(ForeignLanguage.translationSettingsPath). Para una voz mejor: Ajustes → Accesibilidad → Contenido leído → Voces.")
                        }
                    }
                    .searchable(text: $query, prompt: "Buscar idioma")
                }
            }
            .navigationTitle("Idioma de la otra persona")
            .navigationDestination(item: $settingUp) { language in
                LanguageSetupView(language: language) { dismiss() }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .task {
            let found = await ForeignLanguage.available()
            languages = found
            for language in found {
                readiness[language.identifier] = await language.isReady()
            }
        }
    }

    private func row(_ language: ForeignLanguage) -> some View {
        Button {
            selectedID = language == .english ? "" : language.identifier
            Task {
                // Sin descargar: a la pantalla que lo descarga, en vez de cerrar.
                if await language.isReady() {
                    dismiss()
                } else {
                    settingUp = language
                }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.displayName)
                        .foregroundStyle(.primary)
                    if readiness[language.identifier] == false {
                        Text("Sin descargar")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Spacer()
                if language == selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
    }
}
