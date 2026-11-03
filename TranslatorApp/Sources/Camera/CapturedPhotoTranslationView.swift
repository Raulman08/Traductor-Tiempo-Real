import SwiftUI
import UIKit
import Vision

/// La foto congelada con la traducción encima de cada texto (modo "capturar" de la cámara): más
/// cómodo que en vivo para leer un menú o un cartel largo. El texto se lee con Vision
/// (`VNRecognizeTextRequest`, en el iPhone, sin conexión).
struct CapturedPhotoTranslationView: View {
    let image: UIImage
    let translator: CameraTextTranslator

    /// Un texto de la foto: dónde está (0-1, origen arriba a la izquierda) y su traducción.
    private struct Block: Identifiable {
        let id = UUID()
        let original: String
        let box: CGRect
        var translation: String?
    }

    @State private var blocks: [Block] = []
    @State private var isReading = true
    @State private var showOriginal = false

    var body: some View {
        GeometryReader { geometry in
            let frame = Self.fittedRect(for: image.size, in: geometry.size)
            ZStack(alignment: .topLeading) {
                Color.black
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                if !showOriginal {
                    ForEach(blocks) { block in
                        if let translation = block.translation {
                            let rect = CGRect(
                                x: frame.minX + block.box.minX * frame.width,
                                y: frame.minY + block.box.minY * frame.height,
                                width: block.box.width * frame.width,
                                height: block.box.height * frame.height
                            )
                            Text(translation)
                                .font(.system(size: max(11, rect.height * 0.6), weight: .semibold))
                                .minimumScaleFactor(0.3)
                                .lineLimit(3)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.black)
                                .frame(width: rect.width + 4, height: rect.height + 4)
                                .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 4))
                                .position(x: rect.midX, y: rect.midY)
                                .textSelection(.enabled)
                        }
                    }
                }
                if isReading {
                    ProgressView()
                        .tint(.white)
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                }
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottom) {
            // Mantener pulsado para ver el original debajo.
            Text(showOriginal ? "Original" : "Mantén pulsado para ver el original")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 30)
        }
        .onLongPressGesture(minimumDuration: 0.2, perform: {}, onPressingChanged: { pressing in
            showOriginal = pressing
        })
        .task {
            await read()
        }
    }

    private func read() async {
        let found = await Self.recognizeText(in: image)
        blocks = found.map { Block(original: $0.text, box: $0.box) }
        isReading = false
        for index in blocks.indices {
            let translation = await translator.translate(blocks[index].original)
            blocks[index].translation = translation
        }
    }

    /// Lo que ocupa la imagen dentro del hueco, con `scaledToFit`.
    private static func fittedRect(for imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    /// Los textos de la foto con su caja, fuera del hilo principal. Vision da las cajas de 0 a 1
    /// con el origen abajo a la izquierda: se pasan a origen arriba (como SwiftUI).
    @concurrent
    nonisolated private static func recognizeText(in image: UIImage) async -> [(text: String, box: CGRect)] {
        guard let cgImage = image.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: Self.orientation(of: image))
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        return (request.results ?? []).compactMap { observation in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            let box = observation.boundingBox
            return (text, CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
        }
    }

    private nonisolated static func orientation(of image: UIImage) -> CGImagePropertyOrientation {
        switch image.imageOrientation {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
