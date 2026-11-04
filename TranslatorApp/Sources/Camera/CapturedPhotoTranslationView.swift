import SwiftUI
import UIKit
import Vision

/// La foto congelada con la traducción encima de cada texto (modo "capturar" de la cámara): más
/// cómodo que en vivo para leer un menú o un cartel largo. El texto se lee con Vision
/// (`VNRecognizeTextRequest`, en el iPhone, sin conexión).
///
/// - **Zoom** (03/11/2026, petición del usuario): pellizcar para ampliar, arrastrar para moverse,
///   doble toque para volver.
/// - **Recuadro** ("Seleccionar"): se dibuja con el dedo; abajo sale la traducción de todo lo que
///   queda dentro, junto y en orden de lectura (traducido de una vez, con más contexto que bloque a
///   bloque), para leerla y copiarla.
/// - Mantener pulsado: el original sin traducciones encima.
struct CapturedPhotoTranslationView: View {
    let image: UIImage
    let translator: CameraTextTranslator
    /// Modo recuadro: el dedo dibuja un rectángulo en vez de mover la imagen.
    @Binding var isSelecting: Bool

    /// Un texto de la foto: sus esquinas (0-1, origen arriba a la izquierda) y su traducción.
    private struct Block: Identifiable {
        let id = UUID()
        let original: String
        let quad: TextQuad
        var translation: String?
    }

    @State private var blocks: [Block] = []
    @State private var isReading = true
    @State private var showOriginal = false

    // Zoom: escala y desplazamiento confirmados, y los del gesto en curso.
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var pan: CGSize = .zero

    // Recuadro: en coordenadas de la pantalla mientras se dibuja.
    @State private var selectionStart: CGPoint?
    @State private var selectionEnd: CGPoint?
    @State private var selectedOriginal = ""
    @State private var selectedTranslation: String?
    @State private var isTranslatingSelection = false
    @State private var selectionFailed = false

    private static let photoSpace = "photo"

    private var currentScale: CGFloat { max(1, min(6, scale * pinch)) }
    private var currentOffset: CGSize {
        CGSize(width: offset.width + pan.width, height: offset.height + pan.height)
    }

    var body: some View {
        GeometryReader { geometry in
            let frame = Self.fittedRect(for: image.size, in: geometry.size)
            ZStack(alignment: .topLeading) {
                Color.black
                photoWithTranslations(frame: frame)
                    .scaleEffect(currentScale)
                    .offset(currentOffset)
                if let rect = selectionRect {
                    Rectangle()
                        .strokeBorder(Color.yellow, lineWidth: 2)
                        .background(Color.yellow.opacity(0.12))
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }
                if isReading {
                    ProgressView()
                        .tint(.white)
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                }
                // Capa propia para el recuadro: un gesto de una vista hija va antes que los de la
                // madre. Con todos en la misma vista, mantener pulsado o el doble toque se quedaban
                // el dedo y no se dibujaba nada (04/11/2026).
                if isSelecting {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(selectionGesture(frame: frame, size: geometry.size))
                }
            }
            .coordinateSpace(name: Self.photoSpace)
            .contentShape(Rectangle())
            .gesture(zoomGesture)
            .onTapGesture(count: 2) {
                withAnimation(.spring(response: 0.3, dampingFraction: 1)) {
                    if scale > 1 {
                        scale = 1
                        offset = .zero
                    } else {
                        scale = 2.5
                    }
                }
            }
            .onLongPressGesture(minimumDuration: 0.3, perform: {}, onPressingChanged: { pressing in
                showOriginal = pressing && !isSelecting
            })
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottom) { bottomPanel }
        .onChange(of: isSelecting) {
            selectionStart = nil
            selectionEnd = nil
            selectedTranslation = nil
            selectedOriginal = ""
            selectionFailed = false
        }
        .task {
            await read()
        }
    }

    /// La foto y, encima de cada texto, su traducción (todo junto, para que el zoom los mueva igual).
    private func photoWithTranslations(frame: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
            if !showOriginal {
                ForEach(blocks) { block in
                    if let translation = block.translation {
                        // Con el tamaño y el ángulo del texto que tapa (una línea que se encoge).
                        let placement = block.quad.scaled(to: frame).placement(characterCount: block.original.count)
                        Text(translation)
                            .font(.system(size: max(8, placement.height * 0.75), weight: .semibold))
                            .minimumScaleFactor(0.25)
                            .lineLimit(1)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 2)
                            .frame(width: placement.width + 4, height: placement.height + 4)
                            .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 3))
                            .rotationEffect(.radians(placement.angle))
                            .position(placement.center)
                    }
                }
            }
        }
    }

    // MARK: Gestos

    private var zoomGesture: some Gesture {
        let magnify = MagnifyGesture()
            .updating($pinch) { value, state, _ in
                state = value.magnification
            }
            .onEnded { value in
                scale = max(1, min(6, scale * value.magnification))
                if scale == 1 { offset = .zero }
            }
        // Moverse solo con zoom (sin zoom no hay nada que mover).
        let drag = DragGesture(minimumDistance: 10)
            .updating($pan) { value, state, _ in
                if scale > 1 { state = value.translation }
            }
            .onEnded { value in
                guard scale > 1 else { return }
                offset.width += value.translation.width
                offset.height += value.translation.height
            }
        return SimultaneousGesture(magnify, drag)
    }

    private func selectionGesture(frame: CGRect, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.photoSpace))
            .onChanged { value in
                selectionStart = value.startLocation
                selectionEnd = value.location
            }
            .onEnded { _ in
                selectBlocks(frame: frame, size: size)
            }
    }

    private var selectionRect: CGRect? {
        guard isSelecting, let start = selectionStart, let end = selectionEnd else { return nil }
        return CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y),
            width: abs(end.x - start.x), height: abs(end.y - start.y)
        )
    }

    /// Los textos dentro del recuadro, en orden de lectura, y su traducción de una vez. El
    /// recuadro está en coordenadas de la pantalla: se deshace el zoom para compararlo con las
    /// cajas de los textos.
    private func selectBlocks(frame: CGRect, size: CGSize) {
        guard let rect = selectionRect, rect.width > 8, rect.height > 8 else { return }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        func toImage(_ point: CGPoint) -> CGPoint {
            let x = center.x + (point.x - center.x - currentOffset.width) / currentScale
            let y = center.y + (point.y - center.y - currentOffset.height) / currentScale
            return CGPoint(x: (x - frame.minX) / frame.width, y: (y - frame.minY) / frame.height)
        }
        let a = toImage(rect.origin)
        let b = toImage(CGPoint(x: rect.maxX, y: rect.maxY))
        let area = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        let inside = blocks.filter { $0.quad.boundingBox.intersects(area) }
        let imageRect = CGRect(origin: .zero, size: image.size)
        let placements = inside.map { $0.quad.scaled(to: imageRect).placement(characterCount: $0.original.count) }
        let chosen = TextQuad.readingOrder(of: placements).map { inside[$0] }
        print("[Traductor] Cámara: recuadro con \(chosen.count) de \(blocks.count) textos")
        selectedOriginal = chosen.map(\.original).joined(separator: "\n")
        selectedTranslation = nil
        selectionFailed = false
        guard !selectedOriginal.isEmpty else { return }
        let text = selectedOriginal
        isTranslatingSelection = true
        Task {
            let translation = await translator.translate(CameraTextTranslator.joinLines(text))
            guard text == selectedOriginal else { return }
            selectedTranslation = translation
            selectionFailed = translation == nil
            isTranslatingSelection = false
        }
    }

    // MARK: Panel de abajo

    @ViewBuilder
    private var bottomPanel: some View {
        if isSelecting {
            VStack(alignment: .leading, spacing: 8) {
                if selectedOriginal.isEmpty {
                    Text("Dibuja un recuadro con el dedo sobre lo que quieres traducir.")
                        .font(.footnote)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            if isTranslatingSelection {
                                ProgressView()
                            } else if let selectedTranslation {
                                Text(selectedTranslation)
                                    .font(.system(size: 17, weight: .semibold))
                                    .textSelection(.enabled)
                            } else if selectionFailed {
                                Text("No se ha traducido: puede que ya esté en tu idioma o que el suyo no esté descargado.")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.orange)
                            }
                            Text(selectedOriginal)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 180)
                    if let selectedTranslation {
                        Button {
                            UIPasteboard.general.string = selectedTranslation
                        } label: {
                            Label("Copiar traducción", systemImage: "doc.on.doc")
                                .font(.footnote.weight(.semibold))
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: 560, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        } else {
            Text(showOriginal ? "Original" : "Pellizca para ampliar · mantén pulsado para ver el original")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 30)
        }
    }

    // MARK: Leer la foto

    private func read() async {
        let found = await Self.recognizeText(in: image)
        blocks = found.map { Block(original: $0.text, quad: $0.quad) }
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

    /// Los textos de la foto con sus esquinas, fuera del hilo principal. Vision las da de 0 a 1 con
    /// el origen abajo a la izquierda: se pasan a origen arriba (como SwiftUI). Con la orientación
    /// de la foto: girada en horizontal también se lee bien.
    @concurrent
    nonisolated private static func recognizeText(in image: UIImage) async -> [(text: String, quad: TextQuad)] {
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
            func flipped(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: 1 - point.y) }
            return (text, TextQuad(
                topLeft: flipped(observation.topLeft),
                topRight: flipped(observation.topRight),
                bottomLeft: flipped(observation.bottomLeft),
                bottomRight: flipped(observation.bottomRight)
            ))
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
