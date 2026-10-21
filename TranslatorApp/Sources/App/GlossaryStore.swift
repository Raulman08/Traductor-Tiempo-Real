import Foundation
import Observation

/// Glosario personal: nombres propios y términos que el usuario oye a menudo (personas, sitios,
/// jerga del trabajo), para que el reconocedor de voz los prefiera en vez de confundirlos con
/// palabras parecidas. `OnDeviceEngine` los pasa como `contextualStrings` en cada frase.
///
/// En `UserDefaults` y no en un JSON en `Documents` como `ConversationStore`: es una lista corta
/// de textos, y así el motor puede leerla directamente (`savedTerms()`) sin depender de que
/// alguien le pase una instancia del store.
@MainActor
@Observable
final class GlossaryStore {
    /// Apple recomienda no pasar más de ~100 frases en `contextualStrings`: con más, el
    /// reconocedor no mejora y puede ir más lento.
    static let maxTerms = 100
    private static let defaultsKey = "glossary.terms"

    private(set) var terms: [String]

    init() {
        terms = Self.savedTerms()
    }

    /// Lo que usa el motor de voz al empezar cada frase: los cambios hechos a mitad de sesión se
    /// aplican desde la frase siguiente.
    static func savedTerms() -> [String] {
        UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
    }

    /// Ignora vacíos y repetidos (sin distinguir mayúsculas). Devuelve si se añadió.
    @discardableResult
    func add(_ term: String) -> Bool {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              terms.count < Self.maxTerms,
              !terms.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else {
            return false
        }
        terms.insert(trimmed, at: 0)
        persist()
        return true
    }

    func delete(at offsets: IndexSet) {
        terms.remove(atOffsets: offsets)
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(terms, forKey: Self.defaultsKey)
    }
}
