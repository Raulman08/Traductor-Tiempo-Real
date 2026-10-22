import Foundation
import Observation

/// Latencias de la sesión actual, para el desplegable "Detalles técnicos" de `ContentView`.
///
/// La cifra principal es el **retraso percibido**: desde que la persona termina una frase hasta
/// que la traducción empieza a sonar en los auriculares — lo que el usuario nota de verdad. El
/// desglose por `PipelineStage` sirve para saber qué eslabón tiene la culpa si sube. Las etapas
/// NO se suman entre sí: `capture` es lo que dura la frase hablada (no es espera) y las demás se
/// solapan cuando hay varias frases en cola.
@MainActor
@Observable
final class LatencyRecorder {
    private(set) var lastDurations: [PipelineStage: Duration] = [:]
    /// Retraso percibido de la última frase que ha empezado a sonar.
    private(set) var lastPerceivedDelay: Duration?
    /// Todos los de la sesión, para la media y el peor caso.
    private(set) var perceivedDelays: [Duration] = []

    var averagePerceivedDelay: Duration? {
        guard !perceivedDelays.isEmpty else { return nil }
        return perceivedDelays.reduce(Duration.zero, +) / perceivedDelays.count
    }

    var worstPerceivedDelay: Duration? {
        perceivedDelays.max()
    }

    func record(_ stage: PipelineStage, duration: Duration) {
        lastDurations[stage] = duration
    }

    func recordPerceivedDelay(_ delay: Duration) {
        lastPerceivedDelay = delay
        perceivedDelays.append(delay)
    }

    func reset() {
        lastDurations.removeAll()
        lastPerceivedDelay = nil
        perceivedDelays.removeAll()
    }
}
