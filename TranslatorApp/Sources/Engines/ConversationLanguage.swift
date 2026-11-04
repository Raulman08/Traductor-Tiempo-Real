import AVFoundation
import Foundation
import NaturalLanguage
import Speech
@preconcurrency import Translation

/// Un idioma de la conversación. Hay dos, los dos a elegir (01/11/2026, "Idiomas libres"):
/// - **`mine`**: el del usuario (español por defecto). Hasta el 01/11/2026 era siempre español.
/// - **`current`**: el de la otra persona (inglés por defecto). Antes se llamaba `ForeignLanguage`.
/// Cualquiera que el iPhone sepa reconocer, traducir al otro y decir en voz alta (`available()`).
///
/// Se guardan en `UserDefaults` y los leen los motores al arrancar (`TranslationDirection` los
/// consulta en cada propiedad): se cambian solo con la conversación parada, para que
/// reconocedor, traducción y voz nunca vayan con idiomas distintos.
nonisolated struct ConversationLanguage: Hashable, Sendable, Identifiable {
    /// Identificador del reconocedor de voz, con región: "en-US", "zh-CN", "fr-FR"…
    let identifier: String

    var id: String { identifier }

    static let english = ConversationLanguage(identifier: "en-US")
    static let spanish = ConversationLanguage(identifier: "es-ES")
    /// El de la otra persona. Nombre de antes ("foreignLanguage"), para conservar lo elegido.
    static let storageKey = "foreignLanguage"
    /// El del usuario.
    static let mineStorageKey = "myLanguage"

    /// El de la otra persona (inglés si nunca se ha cambiado). `UserDefaults` se puede leer desde
    /// cualquier hilo: lo leen también los motores fuera del main actor.
    static var current: ConversationLanguage {
        guard let stored = UserDefaults.standard.string(forKey: storageKey), !stored.isEmpty else { return .english }
        return ConversationLanguage(identifier: stored)
    }

    /// El del usuario (español si nunca se ha cambiado).
    static var mine: ConversationLanguage {
        guard let stored = UserDefaults.standard.string(forKey: mineStorageKey), !stored.isEmpty else { return .spanish }
        return ConversationLanguage(identifier: stored)
    }

    /// Guarda uno de los dos ("" = el de por defecto, para no fijar nada sin querer).
    static func set(_ language: ConversationLanguage, mine: Bool) {
        if mine {
            UserDefaults.standard.set(language == .spanish ? "" : language.identifier, forKey: mineStorageKey)
        } else {
            UserDefaults.standard.set(language == .english ? "" : language.identifier, forKey: storageKey)
        }
    }

    var locale: Locale { Locale(identifier: identifier) }

    /// "en", "zh", "fr"…
    var languageCode: String {
        locale.language.languageCode?.identifier ?? identifier
    }

    var isEnglish: Bool { languageCode == "en" }

    /// El código para ML Kit y Whisper. iOS convierte "tl" (tagalo) en "fil" (filipino), y ellos
    /// solo conocen "tl": sin esto, "este traductor no admite el filipino" (04/11/2026).
    var modelLanguageCode: String {
        languageCode == "fil" ? "tl" : languageCode
    }

    /// Idiomas que Apple no tiene: reconocimiento con Whisper (`WhisperEngine`), traducción con ML
    /// Kit (`ExternalTranslation`) y sin voz (04/11/2026). Al añadir otro, comprobar que ML Kit y
    /// Whisper lo admiten.
    static let externalLanguages = [ConversationLanguage(identifier: "tl-PH")]

    var isExternal: Bool {
        Self.externalLanguages.contains { $0.languageCode == languageCode }
    }

    /// Si hay voz para decirlo. Sin ella, solo texto: la voz por defecto lo leería con el acento de
    /// otro idioma.
    var hasVoice: Bool { !isExternal }

    /// "Inglés (Estados Unidos)", "Chino (China continental)"… en el idioma de la interfaz (el del
    /// iPhone; antes siempre en español).
    var displayName: String {
        if modelLanguageCode == "tl" { return String(localized: "Tagalo (Filipinas)") }
        let name = Locale.current.localizedString(forIdentifier: identifier) ?? identifier
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Solo el idioma, sin región, en minúsculas para frases: "inglés", "chino".
    var name: String {
        // iOS lo llamaría "filipino", y en el selector no se encontraría buscando "tagalo".
        if modelLanguageCode == "tl" { return String(localized: "tagalo") }
        return Locale.current.localizedString(forLanguageCode: languageCode) ?? languageCode
    }

    /// Para la cabecera: "EN", "ZH".
    var shortName: String { modelLanguageCode.uppercased() }

    /// Escritura del chino: tradicional en Taiwán, Hong Kong y Macao; simplificada en el resto.
    private var chineseScript: String {
        let region = locale.region?.identifier ?? ""
        return ["TW", "HK", "MO"].contains(region) ? "Hant" : "Hans"
    }

    /// Para el framework Translation. Sin región, como el "en" → "es" probado en el iPhone (con
    /// región no mejoraba nada); el chino necesita la escritura (simplificado/tradicional).
    var translationLanguage: Locale.Language {
        languageCode == "zh"
            ? Locale.Language(identifier: "zh-\(chineseScript)")
            : Locale.Language(identifier: languageCode)
    }

    /// Para el detector de idioma del texto ("Detectar idioma").
    var nlLanguage: NLLanguage {
        languageCode == "zh" ? NLLanguage(rawValue: "zh-\(chineseScript)") : NLLanguage(rawValue: languageCode)
    }

    /// Si separa las palabras con espacios. El chino, el japonés, el tailandés… no: para
    /// partir en palabras hace falta `words(in:)`, y al unirlas no se pone espacio.
    var usesSpaces: Bool {
        !["zh", "ja", "th", "lo", "km", "my"].contains(languageCode)
    }

    /// Separador al volver a unir palabras.
    var wordSeparator: String { usesSpaces ? " " : "" }

    /// Las palabras del texto tal cual (con sus signos pegados, como al cortar por espacios), en
    /// cualquier idioma: con espacios, por espacios; sin ellos, con el separador de palabras del
    /// sistema (`NLTokenizer`).
    func words(in text: String) -> [String] {
        if usesSpaces {
            return text.split(separator: " ").map(String.init)
        }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(nlLanguage)
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).map { String(text[$0]) }
    }

    /// Frase corta en este idioma para precalentar la voz (la primera síntesis es la más lenta).
    var warmUpPhrase: String {
        [
            "es": "Hola.", "en": "Hello.", "fr": "Bonjour.", "de": "Hallo.", "it": "Ciao.", "pt": "Olá.",
            "zh": "你好。", "ja": "こんにちは。", "ko": "안녕하세요.", "ru": "Привет.", "ar": "مرحبا.",
            "nl": "Hallo.", "pl": "Cześć.", "tr": "Merhaba.", "uk": "Привіт.", "hi": "नमस्ते।",
            "th": "สวัสดี", "vi": "Xin chào.", "id": "Halo.", "sv": "Hej.", "da": "Hej.",
        ][languageCode] ?? "OK."
    }

    /// Los idiomas que este iPhone sabe reconocer, traducir a `partner` y decir en voz alta,
    /// ordenados por nombre, sin el propio `partner`. Para elegir el de la otra persona, `partner`
    /// es el del usuario, y al revés. Tarda (pregunta a varios servicios del sistema): llamarlo
    /// al abrir el selector. En el main actor por `EngineConfiguration`.
    @MainActor
    static func available(pairedWith partner: ConversationLanguage) async -> [ConversationLanguage] {
        let recognizable = await recognizableLocales()
        let voiceLanguages = Set(AVSpeechSynthesisVoice.speechVoices().map(\.language))
        let voiceCodes = Set(voiceLanguages.compactMap { Locale(identifier: $0).language.languageCode?.identifier })
        let availability = LanguageAvailability()
        var result: [ConversationLanguage] = []
        var seen = Set<String>()
        for locale in recognizable {
            let language = ConversationLanguage(identifier: locale.identifier(.bcp47))
            guard language.languageCode != partner.languageCode,
                  seen.insert(language.identifier).inserted,
                  voiceCodes.contains(language.languageCode) else { continue }
            // Con un idioma externo al otro lado traduce ML Kit: lo que diga Apple no cuenta.
            if !partner.isExternal {
                let status = await availability.status(from: language.translationLanguage, to: partner.translationLanguage)
                guard status != .unsupported else { continue }
            }
            result.append(language)
        }
        result += externalLanguages.filter { $0.languageCode != partner.languageCode }
        return result.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    // MARK: Descargas

    /// Lo avisa `LanguageSetupView` al terminar de descargarse la traducción: las vistas ocultas
    /// de traducción se activan entonces (antes lo comprobaban cada 3 s, gastando batería sin
    /// parar mientras faltaba un idioma, 26/10/2026).
    static let translationDownloaded = Notification.Name("ConversationLanguage.translationDownloaded")

    /// Dónde descargar la traducción a mano, si el aviso del sistema no sale o no termina.
    static let translationSettingsPath = String(localized: "Ajustes → Apps → Traducir → Idiomas descargados")

    /// Si la traducción con `partner` (por defecto, el idioma del usuario) ya está descargada.
    ///
    /// `LanguageAvailability` a veces dice que no aunque lo esté: con el inglés, que traducía sin
    /// conexión, y con el chino, "no descargado" al abrir la app y "descargado" al elegirlo
    /// (27/10/2026). En iOS 26, si dice que no, se comprueba de verdad: una sesión con lo
    /// instalado (`installedSource`, que nunca saca avisos) traduce una palabra; si puede, está.
    func isTranslationInstalled(with partner: ConversationLanguage = .mine) async -> Bool {
        if isExternal || partner.isExternal {
            let own = await ExternalTranslation.shared.isDownloaded(self)
            let other = await ExternalTranslation.shared.isDownloaded(partner)
            return own && other
        }
        let target = partner.translationLanguage
        if await LanguageAvailability().status(from: translationLanguage, to: target) == .installed {
            return true
        }
        guard #available(iOS 26.0, *) else { return false }
        return await Self.canTranslate(warmUpPhrase, from: translationLanguage, to: target)
    }

    @available(iOS 26.0, *)
    @concurrent
    private static func canTranslate(_ text: String, from source: Locale.Language, to target: Locale.Language) async -> Bool {
        let session = TranslationSession(installedSource: source, target: target)
        return (try? await session.translate(text)) != nil
    }

    /// Si el modelo de reconocimiento de voz ya está en el iPhone. Con el motor antiguo no hay
    /// nada que descargar (la lista solo tiene los que funcionan sin conexión).
    @MainActor
    func isSpeechModelInstalled() async -> Bool {
        if isExternal { return WhisperModelStore.isDownloaded }
        guard EngineConfiguration.preferSpeechAnalyzer, #available(iOS 26.0, *) else { return true }
        // Con el nombre tal como lo entiende el reconocedor: comparar el texto "zh-CN" con la
        // lista de instalados fallaba si allí venía escrito de otra forma (27/10/2026).
        let wanted = await SpeechTranscriber.supportedLocale(equivalentTo: locale) ?? locale
        let installed = await SpeechTranscriber.installedLocales
        return installed.contains {
            $0.identifier(.bcp47) == wanted.identifier(.bcp47)
                || ($0.language.languageCode == wanted.language.languageCode && $0.region == wanted.region)
        }
    }

    /// iOS deja a cada app como mucho 5 idiomas de reconocimiento reservados a la vez ("Too many
    /// allocated locales, 5 maximum", 24/10/2026, al probar varios idiomas). Antes de descargar
    /// uno nuevo se liberan los que no hacen falta, solo los justos: nunca los de `keeping` (el
    /// idioma del usuario y el que se va a usar), y el inglés el último. Uno liberado se vuelve a descargar
    /// si se elige otra vez.
    @available(iOS 26.0, *)
    static func makeRoomForSpeechModels(keeping: [Locale]) async {
        // `await` también en lo que quizá no sea asíncrono: así compila en cualquier caso.
        let reserved = await AssetInventory.reservedLocales
        let maximum = await AssetInventory.maximumReservedLocales
        let keep = Set(keeping.map { $0.identifier(.bcp47) })
        let candidates = reserved
            .filter { !keep.contains($0.identifier(.bcp47)) }
            .sorted { isEnglish($0) ? false : isEnglish($1) }
        var free = maximum - reserved.count
        let needed = keeping.filter { locale in
            !reserved.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) }
        }.count
        for locale in candidates where free < needed {
            _ = await AssetInventory.release(reservedLocale: locale)
            print("[Traductor] Reconocimiento de voz: liberado \(locale.identifier) (tope de \(maximum) idiomas)")
            free += 1
        }
    }

    private static func isEnglish(_ locale: Locale) -> Bool {
        locale.language.languageCode?.identifier == "en"
    }

    /// Todo listo para usarlo sin conexión.
    @MainActor
    /// Este idioma con `partner` (por defecto, el del usuario): los reconocimientos de los dos y
    /// la traducción entre ellos.
    func isReady(with partner: ConversationLanguage = .mine) async -> Bool {
        let speech = await isSpeechModelInstalled()
        let partnerSpeech = await partner.isSpeechModelInstalled()
        let translation = await isTranslationInstalled(with: partner)
        return speech && partnerSpeech && translation
    }

    /// Con el motor nuevo (iOS 26), los de `SpeechTranscriber`; si no, los de
    /// `SFSpeechRecognizer` que funcionan sin conexión (el motor antiguo lo exige).
    @MainActor
    private static func recognizableLocales() async -> [Locale] {
        if EngineConfiguration.preferSpeechAnalyzer, #available(iOS 26.0, *) {
            return await SpeechTranscriber.supportedLocales
        }
        return Array(SFSpeechRecognizer.supportedLocales()).filter {
            SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition ?? false
        }
    }
}
