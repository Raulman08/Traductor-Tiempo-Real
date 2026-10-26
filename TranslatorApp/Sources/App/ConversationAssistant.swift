import Foundation
import FoundationModels

/// Resumen y preguntas sobre una conversación guardada, con el modelo de Apple Intelligence que
/// corre en el propio iPhone (framework Foundation Models): gratis, sin red y sin que la
/// conversación salga del dispositivo. Paso 7 de docs/MEJORAS.md.
///
/// Cada petición usa una sesión nueva del modelo en vez de una conversación larga con él: la
/// ventana de contexto es pequeña (~4.000 tokens) y la transcripción ya ocupa buena parte, así
/// que acumular preguntas y respuestas la desbordaría enseguida. Coste: cada pregunta se
/// responde sin recordar las anteriores.
@available(iOS 26.0, *)
@MainActor
enum ConversationAssistant {
    /// Tope de texto de la conversación que se le pasa al modelo (~1.700 tokens), para dejar
    /// sitio a las instrucciones, la pregunta y la respuesta. Si la conversación es más larga se
    /// queda el final, que suele ser donde se cierran acuerdos, fechas y cifras.
    private static let maxTranscriptCharacters = 7_000

    /// `nil` si se puede usar; si no, el motivo para enseñárselo al usuario.
    static var unavailableReason: String? {
        let availability = SystemLanguageModel.default.availability
        if case .available = availability { return nil }
        if case .unavailable(let reason) = availability {
            switch reason {
            case .deviceNotEligible:
                return "Este iPhone no es compatible con Apple Intelligence."
            case .appleIntelligenceNotEnabled:
                return "Activa Apple Intelligence en Ajustes → Apple Intelligence y Siri."
            case .modelNotReady:
                return "El modelo de Apple Intelligence todavía se está descargando. Prueba en unos minutos."
            @unknown default:
                break
            }
        }
        return "Apple Intelligence no está disponible ahora mismo."
    }

    static func summarize(_ conversation: SavedConversation) async throws -> String {
        try await ask(
            """
            Resume la conversación en español. Empieza con una frase sobre el tema general y \
            después da los puntos clave en una lista con guiones. Incluye fechas, horas, cifras, \
            precios, nombres y direcciones si aparecen. Sé breve.
            """,
            about: conversation
        )
    }

    static func ask(_ question: String, about conversation: SavedConversation) async throws -> String {
        let session = LanguageModelSession(instructions: instructions(for: conversation))
        return try await session.respond(to: question).content
    }

    /// Para el repaso (paso 12): vocabulario, expresiones y gramática de una frase en el idioma
    /// que se aprende, explicados en español. Si es una palabra suelta (o dos o tres),
    /// significado, ejemplo y cómo se pronuncia.
    /// `context`: si es una parte de una frase, la frase completa, para explicar el sentido que
    /// tiene AHÍ (una palabra puede significar cosas distintas según la frase).
    ///
    /// Solo la frase en el idioma que se aprende: la traducción al español va como referencia y
    /// se pide expresamente no explicarla (antes la explicaba también, y el usuario ya la
    /// entiende: es su idioma, 26/10/2026).
    static func explain(
        _ text: String,
        spanish: String,
        language: ForeignLanguage,
        context: String? = nil
    ) async throws -> String {
        let name = language.name
        let session = LanguageModelSession(
            instructions: """
                Eres un profesor de \(name) para hispanohablantes. Explicas en español, breve y \
                práctico, SOLO el \(name): palabras, expresiones, gramática y pronunciación del \
                texto en \(name). El alumno es nativo de español: nunca expliques el texto en \
                español ni su vocabulario o gramática.
                """
        )
        let contextLine = context.map {
            "Aparece en esta frase: \"\($0)\". Explica sobre todo el sentido que tiene en ella.\n"
        } ?? ""
        if language.words(in: text).count <= 3 {
            return try await session.respond(to: contextLine + wordPrompt(text, spanish: spanish, language: language)).content
        }
        let prompt = contextLine + """
            Frase en \(name) que hay que explicar: "\(text)"
            (Su traducción al español, solo para que sepas qué significa; no la expliques: \
            "\(spanish)")

            Explica en 2 a 4 puntos cortos, con guiones, el vocabulario, las expresiones o la \
            gramática útiles de la frase en \(name): qué significa cada parte en \(name) y por \
            qué se dice así. Si hay alguna expresión hecha, explícala. No repitas la traducción \
            ni comentes palabras en español.\(romanizationNote(for: language))
            """
        return try await session.respond(to: prompt).content
    }

    /// Palabras sueltas, sobre todo las que el usuario sabe escribir pero no pronunciar.
    private static func wordPrompt(_ text: String, spanish: String, language: ForeignLanguage) -> String {
        """
        Palabra o expresión en \(language.name) que hay que explicar: "\(text)"
        (Traducción aproximada al español, solo como referencia; no la expliques: "\(spanish)")

        Responde con estos apartados cortos, con guiones, todos sobre la palabra en \(language.name):
        - Significado: los significados más comunes de la palabra en \(language.name), dichos en español.
        - Ejemplo: una frase corta en \(language.name) que la use, con su traducción.
        - Pronunciación: cómo se pronuncia escrito de forma aproximada con letras del español, \
        qué sílaba lleva el acento, y el error típico de un hispanohablante al decirla.\(romanizationNote(for: language))
        """
    }

    /// Para idiomas que no usan el alfabeto latino: la transcripción habitual (pinyin con tonos,
    /// rōmaji…), que es lo que permite leerlo.
    private static func romanizationNote(for language: ForeignLanguage) -> String {
        switch language.languageCode {
        case "zh": " Escribe también el pinyin con sus tonos."
        case "ja": " Escribe también la lectura en rōmaji (y en kana si hay kanji)."
        case "ko": " Escribe también la romanización."
        case "ru", "uk", "ar", "he", "el", "hi", "th": " Escribe también la transcripción en alfabeto latino."
        default: ""
        }
    }

    private static func instructions(for conversation: SavedConversation) -> String {
        // El idioma de la otra persona en esa conversación (las antiguas, inglés).
        let language = conversation.exchanges.first?.language.name ?? ForeignLanguage.english.name
        return """
        Ayudas a una persona hispanohablante a repasar una conversación que tuvo con alguien que \
        hablaba en \(language). Responde siempre en español, de forma breve y concreta. Usa solo la \
        información de la conversación; si algo no aparece en ella, dilo claramente en vez de \
        inventarlo.

        Conversación, frase a frase en el idioma en que se dijo ("Otra persona" habla en \(language); \
        "Yo" es la persona a la que ayudas y habla en español):
        \(transcript(for: conversation))
        """
    }

    /// Solo el texto original de cada frase: es lo que se dijo de verdad (la traducción automática
    /// puede tener errores) y ocupa la mitad que original + traducción. Con quién lo dijo, para
    /// cuando haya frases del propio usuario ("Responder hablando", modo de dos iPhones).
    private static func transcript(for conversation: SavedConversation) -> String {
        let full = conversation.exchanges
            .map { "- \($0.speaker == .me ? "Yo" : "Otra persona"): \($0.original)" }
            .joined(separator: "\n")
        guard full.count > maxTranscriptCharacters else { return full }
        return "(principio omitido por longitud)\n" + full.suffix(maxTranscriptCharacters)
    }
}
