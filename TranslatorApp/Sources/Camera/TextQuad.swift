import CoreGraphics
import Foundation

/// Las cuatro esquinas de un texto en la imagen, para pintar su traducción con la misma posición,
/// tamaño y **ángulo**. Antes se usaba el rectángulo recto que lo contiene: con el texto de lado
/// (móvil en horizontal con la foto en vertical) salía una etiqueta alta y estrecha, con letras
/// enormes y una o dos por línea (03/11/2026). Origen arriba a la izquierda.
nonisolated struct TextQuad: Sendable, Equatable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomLeft: CGPoint
    var bottomRight: CGPoint

    /// Dónde pintar la etiqueta: centrada, con ese ancho y alto, y girada `angle` (radianes, en
    /// el sentido de las agujas del reloj).
    struct Placement: Sendable, Equatable {
        var center: CGPoint
        var width: CGFloat
        var height: CGFloat
        var angle: CGFloat
    }

    /// De coordenadas 0-1 a las de ese rectángulo.
    func scaled(to rect: CGRect) -> TextQuad {
        func convert(_ point: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + point.y * rect.height)
        }
        return TextQuad(
            topLeft: convert(topLeft),
            topRight: convert(topRight),
            bottomLeft: convert(bottomLeft),
            bottomRight: convert(bottomRight)
        )
    }

    /// El rectángulo recto que lo contiene (para saber si cae dentro del recuadro de selección).
    var boundingBox: CGRect {
        let points = [topLeft, topRight, bottomLeft, bottomRight]
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        let minX = xs.min() ?? 0
        let minY = ys.min() ?? 0
        return CGRect(x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY)
    }

    /// Las esquinas deben estar en coordenadas reales (ya `scaled(to:)`), no 0-1: si no, la
    /// proporción de la imagen deformaría el ángulo. Si vienen rectas pero el texto es claramente
    /// una línea de lado (mucho más alto que ancho, con varias letras), se gira 90°.
    func placement(characterCount: Int) -> Placement {
        let center = CGPoint(
            x: (topLeft.x + topRight.x + bottomLeft.x + bottomRight.x) / 4,
            y: (topLeft.y + topRight.y + bottomLeft.y + bottomRight.y) / 4
        )
        let width = hypot(topRight.x - topLeft.x, topRight.y - topLeft.y)
        let height = hypot(bottomLeft.x - topLeft.x, bottomLeft.y - topLeft.y)
        if height > width * 1.5, characterCount >= 4 {
            return Placement(center: center, width: height, height: width, angle: .pi / 2)
        }
        return Placement(
            center: center,
            width: width,
            height: height,
            angle: atan2(topRight.y - topLeft.y, topRight.x - topLeft.x)
        )
    }

    /// Índices en orden de lectura, siguiendo el ángulo del texto (arriba abajo y de izquierda a
    /// derecha tal como lo lee la persona, aunque en la foto esté de lado).
    static func readingOrder(of placements: [Placement]) -> [Int] {
        guard let angle = placements.first?.angle else { return [] }
        let heights = placements.map(\.height).sorted()
        let lineHeight = max(heights[heights.count / 2], 1)
        let keys = placements.map { placement -> (line: Int, along: CGFloat) in
            let across = -sin(angle) * placement.center.x + cos(angle) * placement.center.y
            let along = cos(angle) * placement.center.x + sin(angle) * placement.center.y
            return (Int((across / lineHeight).rounded()), along)
        }
        return placements.indices.sorted { lhs, rhs in
            keys[lhs].line != keys[rhs].line ? keys[lhs].line < keys[rhs].line : keys[lhs].along < keys[rhs].along
        }
    }
}
