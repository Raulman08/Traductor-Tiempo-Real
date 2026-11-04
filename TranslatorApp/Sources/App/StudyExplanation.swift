import Foundation
import FoundationModels
import SwiftUI

/// "Explicar con IA" con estructura (26/10/2026): cada palabra o expresión de la frase con su
/// traducción y su explicación, en vez de un texto libre con asteriscos de Markdown que se veían
/// tal cual ("**Hello**: Saludo…"). Con `@Generable`, Apple Intelligence tiene que devolver
/// exactamente estos campos (generación guiada), y la pantalla los dibuja con su formato.
///
/// Se guarda en `StudyCard.explanation` como JSON; las explicaciones de antes (texto) se siguen
/// viendo (`StudyExplanationView`, con el Markdown interpretado).
///
/// Pronunciación: antes era un consejo general largo, y el modelo pequeño del iPhone se liaba
/// (repetía palabras, hablaba de una "r" que no había; 26/10/2026). Ahora es corta y por palabra
/// (`sounds`: "je-LOU"), y cada palabra tiene su altavoz para oír la de verdad. El campo antiguo
/// `pronunciation` ya no existe: al leer una explicación guardada con él, se ignora.
@available(iOS 26.0, *)
@Generable
nonisolated struct StudyExplanation: Codable {
    @Generable
    nonisolated struct Item: Codable {
        @Guide(description: "La palabra o expresión tal como aparece en el texto, en el idioma que se aprende. Las expresiones hechas, juntas.")
        var text: String
        @Guide(description: "Su traducción al idioma del alumno con el sentido que tiene en ESTA frase, coherente con la traducción de la frase entera (en 'how are you' = 'cómo estás', 'are' es 'estás', no 'son'). Una a cuatro palabras.")
        var translation: String
        @Guide(description: "Explicación breve en el idioma del alumno (una o dos frases): qué es, cómo se usa o por qué se dice así. No expliques el idioma del alumno.")
        var explanation: String
        @Guide(description: "Solo si el idioma no usa el alfabeto latino: la transcripción (pinyin con tonos, rōmaji…). Si no, vacío.")
        var romanization: String?
        @Guide(description: "Cómo SUENA (no cómo se escribe), escrito con las letras del idioma del alumno como lo leería él, sílabas separadas por guiones y la sílaba fuerte en MAYÚSCULAS. Solo eso, sin explicaciones. Si no estás seguro de cómo suena, déjalo vacío: mejor vacío que mal. Ejemplos de inglés para un hispanohablante: I → ai; you → iu; he → ji; she → shi; we → ui; they → dei; the → de; a → ei; is → is; are → ar; do → du; hello → je-LOU; how → JAU; what → uat; very → VE-ri; well → uel; water → GUO-ter; thank you → ZENK-iu; good morning → gud MOR-ning.")
        var sounds: String?
    }

    @Guide(description: "Las palabras y expresiones del texto, en el mismo orden en que aparecen. Todas las que tengan significado; omite solo signos de puntuación.")
    var items: [Item]
    @Guide(description: "Solo si el texto es una palabra o expresión suelta: una frase corta de ejemplo en el idioma que se aprende, con su traducción entre paréntesis. Si es una frase, vacío.")
    var example: String?

    /// Para guardarla en la tarjeta.
    var encoded: String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func decode(_ stored: String) -> StudyExplanation? {
        try? JSONDecoder().decode(StudyExplanation.self, from: Data(stored.utf8))
    }
}

/// La explicación guardada: cada palabra en su fila (texto en negrita, traducción al lado,
/// explicación debajo), y la pronunciación y el ejemplo aparte. Las de antes, texto con su
/// Markdown interpretado.
struct StudyExplanationView: View {
    let stored: String
    /// Para el altavoz de cada palabra.
    let language: ConversationLanguage

    var body: some View {
        if #available(iOS 26.0, *), let explanation = StudyExplanation.decode(stored) {
            structured(explanation)
        } else {
            Text(Self.markdown(stored))
                .font(.system(size: 15))
                .textSelection(.enabled)
        }
    }

    @available(iOS 26.0, *)
    private func structured(_ explanation: StudyExplanation) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(explanation.items.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.text)
                            .font(.system(size: 17, weight: .semibold))
                        Text(item.translation)
                            .font(.system(size: 15))
                            .foregroundStyle(.tint)
                        Spacer(minLength: 0)
                        if language.hasVoice {
                            Button {
                                Pronunciation.shared.speak(item.text, language: language)
                            } label: {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 15))
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Escuchar «\(item.text)»")
                        }
                    }
                    let reading = [item.romanization, item.sounds]
                        .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    if !reading.isEmpty {
                        Text(reading.joined(separator: " · "))
                            .font(.system(size: 14, weight: .medium).italic())
                            .foregroundStyle(.primary.opacity(0.8))
                    }
                    Text(item.explanation)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
            }
            if let example = explanation.example, !example.isEmpty {
                note("Ejemplo", systemImage: "text.quote", text: example)
            }
        }
        .textSelection(.enabled)
    }

    private func note(_ title: String, systemImage: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.system(size: 14))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Las explicaciones de antes venían con Markdown (`**negrita**`): se interpreta en vez de
    /// enseñar los asteriscos, conservando los saltos de línea.
    private static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}
