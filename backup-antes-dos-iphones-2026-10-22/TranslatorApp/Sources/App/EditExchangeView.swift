import SwiftUI

/// Corregir a mano una frase que no se reconoció bien, en el chat en vivo o en una conversación
/// guardada (petición del usuario, 22/10/2026). Se puede cambiar lo que se dijo y su traducción;
/// "Volver a traducir" rehace la traducción a partir del original corregido.
struct EditExchangeView: View {
    let exchange: ConversationExchange
    let onSave: (_ original: String, _ translation: String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var original: String
    @State private var translation: String
    @State private var isTranslating = false
    @State private var errorMessage: String?

    init(exchange: ConversationExchange, onSave: @escaping (_ original: String, _ translation: String) -> Void) {
        self.exchange = exchange
        self.onSave = onSave
        _original = State(initialValue: exchange.original)
        _translation = State(initialValue: exchange.translation)
    }

    private var originalLanguage: String {
        exchange.direction == .englishToSpanish ? "inglés" : "español"
    }

    private var translationLanguage: String {
        exchange.direction == .englishToSpanish ? "español" : "inglés"
    }

    private var trimmedOriginal: String {
        original.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedTranslation: String {
        translation.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Lo que se dijo", text: $original, axis: .vertical)
                        .lineLimit(2...6)
                } header: {
                    Text("Lo que se dijo (\(originalLanguage))")
                } footer: {
                    Text(exchange.speaker == .me ? "Lo que dijiste tú." : "Lo que dijo la otra persona.")
                }

                Section {
                    TextField("Traducción", text: $translation, axis: .vertical)
                        .lineLimit(2...6)
                    Button {
                        Task { await retranslate() }
                    } label: {
                        if isTranslating {
                            HStack {
                                ProgressView()
                                Text("Traduciendo…")
                            }
                        } else {
                            Label("Volver a traducir", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(trimmedOriginal.isEmpty || isTranslating)
                } header: {
                    Text("Traducción (\(translationLanguage))")
                } footer: {
                    Text("Si corriges lo que se dijo, pulsa «Volver a traducir», o corrige la traducción a mano.")
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Editar frase")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        onSave(trimmedOriginal, trimmedTranslation)
                        dismiss()
                    }
                    .disabled(trimmedOriginal.isEmpty || trimmedTranslation.isEmpty || isTranslating)
                }
            }
        }
    }

    /// Mismo traductor que la conversación en vivo (la vista que lo aloja sigue montada debajo
    /// de esta hoja).
    private func retranslate() async {
        isTranslating = true
        errorMessage = nil
        defer { isTranslating = false }
        do {
            translation = try await TranslationBridge.bridge(for: exchange.direction).translate(trimmedOriginal)
        } catch {
            errorMessage = "No se pudo traducir: \(error.localizedDescription)"
        }
    }
}

/// Etiqueta pequeña para las frases corregidas a mano.
struct EditedBadge: View {
    var body: some View {
        Label("Editada", systemImage: "pencil")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
    }
}
