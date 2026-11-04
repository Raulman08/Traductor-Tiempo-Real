import SwiftUI

/// Los dos idiomas de la conversación (se abre tocando "EN → ES" en la cabecera): el del usuario
/// y el de la otra persona, cada uno con la lista completa, y un botón para intercambiarlos.
/// Hasta el 01/11/2026 el usuario hablaba siempre español y solo se elegía el otro.
/// Solo se abre con la conversación parada.
struct LanguagesView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ConversationLanguage.mineStorageKey) private var mineID = ""
    @AppStorage(ConversationLanguage.storageKey) private var otherID = ""

    private var mine: ConversationLanguage {
        mineID.isEmpty ? .spanish : ConversationLanguage(identifier: mineID)
    }

    private var other: ConversationLanguage {
        otherID.isEmpty ? .english : ConversationLanguage(identifier: otherID)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        LanguagePickerView(role: .mine)
                    } label: {
                        LabeledContent("Tu idioma principal", value: mine.displayName)
                    }
                    NavigationLink {
                        LanguagePickerView(role: .other)
                    } label: {
                        LabeledContent("La otra persona habla", value: other.displayName)
                    }
                } footer: {
                    Text("Lo que dice la otra persona se traduce a tu idioma principal, y lo que dices tú, al suyo. En tu idioma principal te explica también el Repaso.")
                }
                Section {
                    Button {
                        let previousMine = mine
                        ConversationLanguage.set(other, mine: true)
                        ConversationLanguage.set(previousMine, mine: false)
                    } label: {
                        Label("Intercambiar idiomas", systemImage: "arrow.left.arrow.right")
                    }
                }
            }
            .navigationTitle("Idiomas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
    }
}

/// Elegir uno de los dos idiomas. La lista sale del propio iPhone
/// (`ConversationLanguage.available(pairedWith:)`): los idiomas que sabe reconocer, traducir al
/// otro idioma de la conversación y decir en voz alta. Dice cuáles están descargados; al elegir
/// uno que no, abre `LanguageSetupView`, que lo descarga. Va dentro de una `NavigationStack`
/// (la de `LanguagesView`, o la de quien lo presente).
struct LanguagePickerView: View {
    enum Role {
        /// El del usuario.
        case mine
        /// El de la otra persona.
        case other
    }

    let role: Role
    @Environment(\.dismiss) private var dismiss
    @State private var languages: [ConversationLanguage]?
    @State private var query = ""
    /// Si cada idioma está descargado del todo (reconocimiento y traducción con el otro); se
    /// rellena después de la lista, idioma a idioma.
    @State private var readiness: [String: Bool] = [:]
    /// Elegido pero sin descargar: se abre la pantalla de descarga.
    @State private var settingUp: ConversationLanguage?

    private var selected: ConversationLanguage {
        role == .mine ? .mine : .current
    }

    /// El otro idioma de la conversación: la traducción tiene que ser con él.
    private var partner: ConversationLanguage {
        role == .mine ? .current : .mine
    }

    private var filtered: [ConversationLanguage] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard let languages else { return [] }
        guard !trimmed.isEmpty else { return languages }
        return languages.filter {
            $0.displayName.localizedStandardContains(trimmed) || $0.identifier.localizedStandardContains(trimmed)
        }
    }

    var body: some View {
        Group {
            if languages == nil {
                ProgressView("Buscando idiomas…")
            } else {
                List {
                    Section {
                        ForEach(filtered) { language in
                            row(language)
                        }
                    } header: {
                        if role == .mine {
                            Text("El tuyo: la app te traduce a él, te explica y te enseña en él.")
                        }
                    } footer: {
                        Text("Al elegir un idioma sin descargar, se descarga aquí mismo; después funciona sin conexión. La traducción también se puede descargar en \(ConversationLanguage.translationSettingsPath). Para una voz mejor: Ajustes → Accesibilidad → Contenido leído → Voces.")
                    }
                }
                .searchable(text: $query, prompt: "Buscar idioma")
            }
        }
        .navigationTitle(role == .mine ? String(localized: "Idioma principal") : String(localized: "Idioma de la otra persona"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $settingUp) { language in
            LanguageSetupView(language: language, partner: partner) { dismiss() }
        }
        .task {
            let found = await ConversationLanguage.available(pairedWith: partner)
            languages = found
            for language in found {
                readiness[language.identifier] = await language.isReady(with: partner)
            }
        }
    }

    private func row(_ language: ConversationLanguage) -> some View {
        Button {
            ConversationLanguage.set(language, mine: role == .mine)
            Task {
                // Sin descargar: a la pantalla que lo descarga, en vez de volver.
                if await language.isReady(with: partner) {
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
                    if !language.hasVoice {
                        Text("Sin voz: lo que se traduzca a este idioma solo se lee")
                            .font(.caption)
                            .foregroundStyle(.secondary)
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
