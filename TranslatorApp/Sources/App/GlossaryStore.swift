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

    // MARK: Corrección al cerrar la frase

    /// Cambia por el término del glosario las palabras que se le parecen mucho: con mayúscula
    /// (los nombres los escribe así el reconocedor), de al menos 4 letras, y a una letra de
    /// diferencia (dos si el término es largo): "Rahul" → "Raul". Solo términos de una palabra.
    /// Red de seguridad para cuando el contexto del analizador no basta (26/10/2026).
    nonisolated static func corrected(_ text: String, terms: [String]) -> String {
        let candidates = terms
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 4 && !$0.contains(" ") }
        guard !candidates.isEmpty else { return text }
        return text.split(separator: " ", omittingEmptySubsequences: false).map { raw -> String in
            let word = String(raw)
            let core = word.trimmingCharacters(in: .punctuationCharacters)
            guard core.count >= 3, core.first?.isUppercase == true,
                  let range = word.range(of: core) else { return word }
            let lowered = core.lowercased()
            for term in candidates {
                let target = term.lowercased()
                if target == lowered { return word }
                let allowed = term.count >= 8 ? 2 : 1
                if abs(target.count - lowered.count) <= allowed, distance(lowered, target) <= allowed {
                    return word.replacingCharacters(in: range, with: term)
                }
            }
            return word
        }.joined(separator: " ")
    }

    /// Distancia de edición (letras que hay que cambiar, quitar o poner).
    nonisolated private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a)
        let b = Array(b)
        var previous = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...max(b.count, 1) where !b.isEmpty {
                current[j] = min(
                    previous[j] + 1,
                    current[j - 1] + 1,
                    previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)
                )
            }
            previous = current
        }
        return previous[b.count]
    }

    private func persist() {
        UserDefaults.standard.set(terms, forKey: Self.defaultsKey)
    }
}
