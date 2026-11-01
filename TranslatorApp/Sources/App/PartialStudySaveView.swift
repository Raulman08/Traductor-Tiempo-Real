import SwiftUI
import UIKit

/// "Guardar una parte…": elegir unas palabras de una frase para el Repaso, en vez de la frase
/// entera (petición del usuario, 22/10/2026: en frases largas solo interesan unas palabras o un
/// trozo). Se toca una palabra, o la primera y la última de un trozo; el significado se traduce
/// solo (se puede corregir) y la frase completa se guarda como contexto.
struct PartialStudySaveView: View {
    let exchange: ConversationExchange
    let store: StudyStore
    @Environment(\.dismiss) private var dismiss

    /// Las palabras de la frase en su idioma, tal cual (con sus signos; en chino, partidas con el
    /// separador de palabras del sistema).
    private let words: [String]
    /// Palabras elegidas (índices seguidos).
    @State private var selection: ClosedRange<Int>?
    /// Primer toque de un trozo, esperando el segundo (la última palabra).
    @State private var anchor: Int?
    @State private var meaning = ""
    @State private var isTranslating = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(exchange: ConversationExchange, store: StudyStore) {
        self.exchange = exchange
        self.store = store
        words = exchange.language.words(in: exchange.foreign)
    }

    /// Lo elegido, sin los signos de los extremos ("forecast," → "forecast").
    private var selectedText: String {
        guard let selection else { return "" }
        return words[selection].joined(separator: exchange.language.wordSeparator)
            .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WordFlowLayout(spacing: 8) {
                        ForEach(words.indices, id: \.self) { index in
                            wordChip(index)
                        }
                    }
                    .padding(.vertical, 6)
                } header: {
                    Text("Elige las palabras")
                } footer: {
                    Text("Toca una palabra, o la primera y la última de un trozo de la frase.")
                }

                Section("Frase completa en \(exchange.myLanguage.name)") {
                    Text(exchange.mine)
                        .foregroundStyle(.secondary)
                }

                if !selectedText.isEmpty {
                    Section {
                        HStack {
                            Text(selectedText)
                                .font(.system(size: 18, weight: .semibold))
                            Spacer()
                            PronounceButton(text: selectedText, language: exchange.language)
                        }
                        HStack {
                            TextField("Significado", text: $meaning, axis: .vertical)
                            if isTranslating {
                                ProgressView()
                            }
                        }
                    } header: {
                        Text("Vas a guardar")
                    } footer: {
                        Text("El significado se traduce solo; puedes corregirlo. Se guarda también la frase completa para recordar dónde la oíste (y para «Explicar con IA»).")
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Guardar una parte")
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
                            .disabled(selectedText.isEmpty || isTranslating)
                    }
                }
            }
            // Cada vez que cambia lo elegido, se traduce de nuevo.
            .task(id: selectedText) {
                await translateSelection()
            }
        }
    }

    private func wordChip(_ index: Int) -> some View {
        let isSelected = selection?.contains(index) ?? false
        let isAnchor = anchor == index
        return Text(words[index])
            .font(.system(size: 17, weight: isSelected ? .semibold : .regular))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(
                isSelected ? Color.accentColor : Color(.secondarySystemFill),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay {
                if isAnchor {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .onTapGesture { tap(index) }
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// Primer toque: esa palabra (y queda "pendiente" de un segundo toque). Segundo toque en otra
    /// palabra: el trozo entre las dos. Cualquier otro toque: empezar de nuevo desde ahí.
    private func tap(_ index: Int) {
        if let anchor, anchor != index {
            selection = min(anchor, index)...max(anchor, index)
            self.anchor = nil
        } else if anchor == index {
            // Volver a tocar la misma: queda solo esa palabra.
            self.anchor = nil
        } else {
            selection = index...index
            anchor = index
        }
    }

    private func translateSelection() async {
        let text = selectedText
        guard !text.isEmpty else {
            meaning = ""
            return
        }
        isTranslating = true
        defer { isTranslating = false }
        if let translated = try? await TranslationBridge.translate(text, direction: .otherToMine, language: exchange.language),
           text == selectedText {
            meaning = translated
        }
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        if let error = await StudyCardSaver.save(
            selectedText,
            meaning: meaning,
            language: exchange.language,
            context: exchange.foreign,
            store: store
        ) {
            errorMessage = error
        } else {
            dismiss()
        }
    }
}

/// Coloca las vistas en filas, pasando a la siguiente cuando no caben (como palabras de un
/// texto).
struct WordFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
