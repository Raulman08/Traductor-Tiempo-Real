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
            recognizedDataTypes: [.text(languages: Self.recognitionLanguages)],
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

    /// Todos los que sabe leer, con los dos de la conversación primero. Sin indicarlo, puede leer
    /// solo los idiomas del iPhone, y el chino se quedaba a medias (04/11/2026).
    private static var recognitionLanguages: [String] {
        let preferred = [ConversationLanguage.current.languageCode, ConversationLanguage.mine.languageCode]
        let supported = DataScannerViewController.supportedTextRecognitionLanguages
        func matches(_ identifier: String) -> Bool {
            preferred.contains(Locale(identifier: identifier).language.languageCode?.identifier ?? "")
        }
        return supported.filter(matches) + supported.filter { !matches($0) }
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
            // Con el tamaño y el ángulo del texto (`bounds`/`center`/`transform`: con un giro, `frame`
            // no vale). Si el móvil está de lado con el giro bloqueado, el texto llega tumbado.
            let placement = Self.quad(of: item.bounds).placement(characterCount: text.transcript.count)
            label.bounds = CGRect(x: 0, y: 0, width: placement.width + 4, height: placement.height + 4)
            label.center = placement.center
            label.transform = CGAffineTransform(rotationAngle: placement.angle)
            label.font = .systemFont(ofSize: max(11, placement.height * 0.75), weight: .semibold)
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

        private static func quad(of bounds: RecognizedItem.Bounds) -> TextQuad {
            TextQuad(
                topLeft: bounds.topLeft,
                topRight: bounds.topRight,
                bottomLeft: bounds.bottomLeft,
                bottomRight: bounds.bottomRight
            )
        }
    }
}

/// Para capturar la imagen desde el botón de la pantalla (el escáner es de UIKit).
@MainActor
final class LiveScannerController {
    weak var scanner: DataScannerViewController?

    func capturePhoto() async -> UIImage? {
        guard let image = try? await scanner?.capturePhoto() else { return nil }
        return Self.upright(image)
    }

    /// Con la pantalla en horizontal, la foto puede llegar en vertical y verse tumbada: se endereza
    /// según la orientación de la pantalla. Si ya viene apaisada, o la pantalla está en vertical
    /// (también con el giro bloqueado), se deja como está.
    private static func upright(_ image: UIImage) -> UIImage {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let orientation = scene?.effectiveGeometry.interfaceOrientation,
              orientation.isLandscape, image.size.height > image.size.width else { return image }
        let size = CGSize(width: image.size.height, height: image.size.width)
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            cg.rotate(by: orientation == .landscapeLeft ? .pi / 2 : -.pi / 2)
            image.draw(in: CGRect(
                x: -image.size.width / 2,
                y: -image.size.height / 2,
                width: image.size.width,
                height: image.size.height
            ))
        }
    }

    /// Solo se lee lo que cae dentro de este rectángulo (en coordenadas de la vista de la cámara);
    /// `nil`, toda la imagen. Para el recuadro de la cámara en vivo.
    func setRegion(_ rect: CGRect?) {
        scanner?.regionOfInterest = rect
    }
}

/// La traducción encima del texto original: fondo claro casi opaco (tapa el original), texto
/// oscuro en una línea que se encoge para caber en el hueco del original.
final class TranslationOverlayLabel: UILabel {
    override init(frame: CGRect) {
        super.init(frame: frame)
        textColor = .black
        backgroundColor = UIColor.white.withAlphaComponent(0.92)
        textAlignment = .center
        numberOfLines = 1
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
