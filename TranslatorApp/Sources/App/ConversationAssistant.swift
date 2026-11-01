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
            Resume la conversación en \(userLanguage(of: conversation).name). Empieza con una frase sobre el tema general y \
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

    /// Para el repaso (paso 12): cada palabra o expresión de un texto en el idioma que se aprende,
    /// con su traducción y una explicación en el idioma del usuario (`explainIn`), más cómo suena
    /// (y un ejemplo si es una palabra suelta). Devuelve `StudyExplanation` en JSON, para guardarlo en la
    /// tarjeta; la pantalla lo dibuja con formato (`StudyExplanationView`).
    /// `context`: si es una parte de una frase, la frase completa, para explicar el sentido que
    /// tiene AHÍ (una palabra puede significar cosas distintas según la frase).
    ///
    /// Solo el idioma que se aprende: la traducción va como referencia y se pide no explicarla (el
    /// usuario es nativo, 26/10/2026). Hasta el 01/11/2026 el usuario era siempre hispanohablante.
    static func explain(
        _ text: String,
        meaning: String,
        language: ConversationLanguage,
        explainIn native: ConversationLanguage = .mine,
        context: String? = nil
    ) async throws -> String {
        let name = language.name
        let nativeName = native.name
        let session = LanguageModelSession(
            instructions: """
                Eres un profesor de \(name) para personas que hablan \(nativeName). Escribe todas \
                las explicaciones y traducciones en \(nativeName), breve y práctico, y explica SOLO \
                el \(name): palabras, expresiones, gramática y pronunciación del texto en \(name). \
                El alumno es nativo de \(nativeName): nunca expliques el texto en \(nativeName) ni \
                su vocabulario o gramática.
                """
        )
        let contextLine = context.map {
            "Aparece en esta frase: \"\($0)\". Explica sobre todo el sentido que tiene en ella.\n"
        } ?? ""
        let prompt = contextLine + """
            Texto en \(name) que hay que explicar: "\(text)"
            (Su traducción al \(nativeName), solo para que sepas qué significa; no la expliques: \
            "\(meaning)")

            Explica palabra a palabra (o por expresiones, si van juntas), en orden: cada una con \
            su traducción al \(nativeName) con el sentido que tiene en este texto (fíjate en la \
            traducción de la frase entera para elegirla), una explicación breve en \(nativeName) \
            de su uso o gramática en \(name) y cómo suena escrita con las letras y la forma de \
            leer del \(nativeName).\(romanizationNote(for: language))
            """
        let response = try await session.respond(to: prompt, generating: StudyExplanation.self)
        return response.content.encoded
    }

    /// Para idiomas que no usan el alfabeto latino: la transcripción habitual (pinyin con tonos,
    /// rōmaji…), que es lo que permite leerlo.
    private static func romanizationNote(for language: ConversationLanguage) -> String {
        switch language.languageCode {
        case "zh": " En cada palabra, pon el pinyin con sus tonos."
        case "ja": " En cada palabra, pon la lectura en rōmaji."
        case "ko": " En cada palabra, pon la romanización."
        case "ru", "uk", "ar", "he", "el", "hi", "th": " En cada palabra, pon la transcripción en alfabeto latino."
        default: ""
        }
    }

    /// El idioma del usuario en esa conversación (las de antes del 01/11/2026, español).
    private static func userLanguage(of conversation: SavedConversation) -> ConversationLanguage {
        conversation.exchanges.first?.myLanguage ?? .spanish
    }

    private static func instructions(for conversation: SavedConversation) -> String {
        // El idioma de la otra persona en esa conversación (las antiguas, inglés).
        let language = conversation.exchanges.first?.language.name ?? ConversationLanguage.english.name
        let mine = userLanguage(of: conversation).name
        return """
        Ayudas a una persona que habla \(mine) a repasar una conversación que tuvo con alguien \
        que hablaba en \(language). Responde siempre en \(mine), de forma breve y concreta. Usa \
        solo la información de la conversación; si algo no aparece en ella, dilo claramente en \
        vez de inventarlo.

        Conversación, frase a frase en el idioma en que se dijo ("Otra persona" habla en \(language); \
        "Yo" es la persona a la que ayudas y habla en \(mine)):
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
