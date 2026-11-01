import SwiftUI
import UIKit

/// Búsqueda en el historial y exportación de conversaciones a texto o PDF (paso 13 de
/// docs/MEJORAS.md).

// MARK: - Búsqueda

extension SavedConversation {
    /// Si la conversación contiene `query` en el nombre, el resumen o cualquier frase (original o
    /// traducción), sin distinguir mayúsculas ni tildes.
    func matches(_ query: String) -> Bool {
        name.localizedStandardContains(query)
            || (summary?.localizedStandardContains(query) ?? false)
            || exchanges.contains { $0.matches(query) }
    }

    /// La primera frase donde aparece `query`, para enseñarla en la fila del resultado.
    func firstMatchingExchange(_ query: String) -> ConversationExchange? {
        exchanges.first { $0.matches(query) }
    }
}

extension ConversationExchange {
    func matches(_ query: String) -> Bool {
        foreign.localizedStandardContains(query) || mine.localizedStandardContains(query)
    }
}

enum SearchHighlight {
    /// Resalta (fondo amarillo) cada aparición de `query` en `text`, sin distinguir mayúsculas ni
    /// tildes. Conserva los estilos que ya tuviera (p. ej. las palabras dudosas en naranja).
    static func highlight(_ text: AttributedString, query: String) -> AttributedString {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return text }
        var result = text
        let plain = String(text.characters)
        var searchStart = plain.startIndex
        while let range = plain.range(
            of: trimmed,
            options: [.caseInsensitive, .diacriticInsensitive],
            range: searchStart..<plain.endIndex
        ) {
            if let attributedRange = Range(range, in: result) {
                result[attributedRange].backgroundColor = .yellow.opacity(0.45)
            }
            searchStart = range.upperBound
        }
        return result
    }

    static func highlight(_ text: String, query: String) -> AttributedString {
        highlight(AttributedString(text), query: query)
    }
}

// MARK: - Exportar

enum ConversationExport {
    /// Texto plano: para pegar en WhatsApp, Notas, un correo…
    static func plainText(for conversation: SavedConversation) -> String {
        var lines = [
            conversation.name,
            conversation.createdAt.formatted(date: .long, time: .shortened),
            "",
        ]
        if let summary = conversation.summary {
            lines += [String(localized: "Resumen:"), summary, ""]
        }
        for exchange in conversation.exchanges {
            lines.append("\(speakerName(exchange)): \(exchange.original)")
            lines.append("   → \(exchange.translation)")
        }
        lines += ["", String(localized: "Traducido con Traductor")]
        return lines.joined(separator: "\n")
    }

    /// Crea un PDF (A4, con varias páginas si hace falta) en la carpeta temporal y devuelve su
    /// URL para compartirlo. Se hace a partir de HTML con el motor de impresión de iOS, que ya
    /// reparte el texto en páginas.
    static func makePDF(for conversation: SavedConversation) throws -> URL {
        let formatter = UIMarkupTextPrintFormatter(markupText: html(for: conversation))
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(formatter, startingAtPageAt: 0)
        let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        // `paperRect`/`printableRect` son de solo lectura en la API pública; el KVC es la forma
        // habitual de fijarlos para generar un PDF sin imprimir.
        renderer.setValue(page, forKey: "paperRect")
        renderer.setValue(page.insetBy(dx: 42, dy: 48), forKey: "printableRect")

        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, page, nil)
        for index in 0..<renderer.numberOfPages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: index, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(safeFileName(conversation.name))
            .appendingPathExtension("pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func html(for conversation: SavedConversation) -> String {
        var body = """
        <h1>\(escape(conversation.name))</h1>
        <p class="date">\(escape(conversation.createdAt.formatted(date: .long, time: .shortened))) · \
        \(conversation.exchanges.count) frases</p>
        """
        if let summary = conversation.summary {
            body += "<div class=\"summary\"><h2>\(String(localized: "Resumen"))</h2><p>\(escape(summary).replacingOccurrences(of: "\n", with: "<br>"))</p></div>"
        }
        for exchange in conversation.exchanges {
            let side = exchange.speaker == .me ? "me" : "other"
            body += """
            <div class="exchange \(side)">
              <div class="who">\(escape(speakerName(exchange)))</div>
              <div class="original">\(escape(exchange.original))</div>
              <div class="translation">\(escape(exchange.translation))</div>
            </div>
            """
        }
        return """
        <html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, Helvetica; color: #1c1c1e; font-size: 12pt; }
        h1 { font-size: 20pt; margin-bottom: 2pt; }
        h2 { font-size: 12pt; margin: 0 0 4pt 0; }
        .date { color: #8a8a8e; margin-top: 0; }
        .summary { background: #f2f2f7; padding: 10pt; border-radius: 8pt; margin: 12pt 0; }
        .exchange { margin: 10pt 0; page-break-inside: avoid; }
        .exchange.me { text-align: right; }
        .who { font-size: 9pt; color: #8a8a8e; text-transform: uppercase; }
        .original { color: #6e6e73; }
        .translation { font-weight: 600; font-size: 13pt; }
        </style></head><body>\(body)</body></html>
        """
    }

    private static func speakerName(_ exchange: ConversationExchange) -> String {
        exchange.speaker == .me ? String(localized: "Yo") : String(localized: "Otra persona")
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// El nombre por defecto lleva fecha con "/" y ":", que no valen en un nombre de archivo.
    private static func safeFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? String(localized: "Conversación") : String(localized: "Conversación \(cleaned)")
    }
}

/// Hoja de compartir del sistema para un archivo generado al momento (el PDF), cuando ya no hay
/// un `ShareLink` con el archivo preparado de antemano.
struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
