import SwiftUI
import UIKit
import VisionKit

/// La cámara en vivo con la traducción pintada encima de cada texto (estilo Google Lens).
/// `DataScannerViewController` (VisionKit, lo mismo que "Texto en vivo") encuentra los bloques de
/// texto y dice dónde están en la imagen; encima de cada uno se pone una etiqueta con su
/// traducción, en sus mismas coordenadas (`overlayContainerView`), y se mueve con él.
struct LiveTextScannerView: UIViewControllerRepresentable {
    let translator: CameraTextTranslator
    /// Para el botón de capturar: la vista guarda aquí el escáner.
    let controller: LiveScannerController

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.text()],
            qualityLevel: .balanced,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: true,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: false,
            isHighlightingEnabled: false
        )
        scanner.delegate = context.coordinator
        controller.scanner = scanner
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning {
            try? scanner.startScanning()
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(translator: translator)
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let translator: CameraTextTranslator
        /// Una etiqueta por bloque de texto reconocido.
        private var labels: [RecognizedItem.ID: UILabel] = [:]
        /// El texto que tenía cada bloque la última vez (si cambia, se vuelve a traducir).
        private var texts: [RecognizedItem.ID: String] = [:]

        init(translator: CameraTextTranslator) {
            self.translator = translator
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            addedItems.forEach { place($0, in: scanner) }
        }

        func dataScanner(_ scanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            updatedItems.forEach { place($0, in: scanner) }
        }

        func dataScanner(_ scanner: DataScannerViewController, didRemove removedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in removedItems {
                labels.removeValue(forKey: item.id)?.removeFromSuperview()
                texts[item.id] = nil
            }
        }

        private func place(_ item: RecognizedItem, in scanner: DataScannerViewController) {
            guard case .text(let text) = item else { return }
            let label = labels[item.id] ?? makeLabel(in: scanner.overlayContainerView, id: item.id)
            label.frame = Self.rect(of: item.bounds).insetBy(dx: -2, dy: -2)
            label.font = .systemFont(ofSize: max(11, label.frame.height * 0.6), weight: .semibold)
            let transcript = text.transcript
            guard texts[item.id] != transcript else { return }
            texts[item.id] = transcript
            // Oculta hasta que llegue su traducción (o si no hace falta traducirla).
            label.isHidden = true
            let id = item.id
            Task { [weak self] in
                let translation = await self?.translator.translate(transcript)
                guard let self, self.texts[id] == transcript, let label = self.labels[id] else { return }
                label.text = translation
                label.isHidden = translation == nil
            }
        }

        private func makeLabel(in container: UIView, id: RecognizedItem.ID) -> UILabel {
            let label = TranslationOverlayLabel()
            container.addSubview(label)
            labels[id] = label
            return label
        }

        /// El rectángulo que contiene las cuatro esquinas del texto (puede venir inclinado).
        private static func rect(of bounds: RecognizedItem.Bounds) -> CGRect {
            let points = [bounds.topLeft, bounds.topRight, bounds.bottomLeft, bounds.bottomRight]
            let xs = points.map(\.x)
            let ys = points.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return .zero }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }
}

/// Para capturar la imagen desde el botón de la pantalla (el escáner es de UIKit).
@MainActor
final class LiveScannerController {
    weak var scanner: DataScannerViewController?

    func capturePhoto() async -> UIImage? {
        try? await scanner?.capturePhoto()
    }

    /// Solo se lee lo que cae dentro de este rectángulo (en coordenadas de la vista de la cámara);
    /// `nil`, toda la imagen. Para el recuadro de la cámara en vivo.
    func setRegion(_ rect: CGRect?) {
        scanner?.regionOfInterest = rect
    }
}

/// La traducción encima del texto original: fondo claro casi opaco (tapa el original), texto
/// oscuro que se encoge para caber en el hueco del original.
final class TranslationOverlayLabel: UILabel {
    override init(frame: CGRect) {
        super.init(frame: frame)
        textColor = .black
        backgroundColor = UIColor.white.withAlphaComponent(0.92)
        textAlignment = .center
        numberOfLines = 0
        adjustsFontSizeToFitWidth = true
        minimumScaleFactor = 0.3
        layer.cornerRadius = 4
        layer.masksToBounds = true
        isHidden = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no se usa")
    }
}
