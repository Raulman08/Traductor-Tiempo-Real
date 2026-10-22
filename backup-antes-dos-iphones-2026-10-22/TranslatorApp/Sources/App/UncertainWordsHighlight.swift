import SwiftUI

/// Presentación de las palabras dudosas (paso 11 de docs/MEJORAS.md), compartida por el chat en
/// vivo (`ContentView`) y el detalle de las conversaciones guardadas.
extension ConversationExchange {
    /// El texto original con las palabras dudosas en naranja y subrayadas.
    var highlightedOriginal: AttributedString {
        let uncertain = Set(uncertainWords.map { Self.normalized($0) })
        guard !uncertain.isEmpty else { return AttributedString(original) }
        let tokens = original.split(separator: " ", omittingEmptySubsequences: false)
        var result = AttributedString()
        for (index, token) in tokens.enumerated() {
            var piece = AttributedString(String(token))
            if uncertain.contains(Self.normalized(token)) {
                piece.foregroundColor = .orange
                piece.underlineStyle = .single
            }
            result += piece
            if index < tokens.count - 1 {
                result += AttributedString(" ")
            }
        }
        return result
    }
}

/// Aviso bajo la traducción cuando el reconocedor dudó de alguna palabra: la traducción puede no
/// ser fiable.
struct UncertainTranslationNote: View {
    var body: some View {
        Label("Puede que no se haya entendido bien", systemImage: "questionmark.circle")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.orange)
    }
}
