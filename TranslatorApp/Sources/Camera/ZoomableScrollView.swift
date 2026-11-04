import SwiftUI
import UIKit

/// Dónde está el zoom ahora. Un objeto y no un `@State`: cambia en cada fotograma mientras se mueve
/// la foto y no debe redibujar la pantalla; solo se lee al terminar un recuadro.
@MainActor
final class PhotoZoomState {
    var scale: CGFloat = 1
    var offset: CGPoint = .zero

    /// De coordenadas de la pantalla a las de la foto sin zoom.
    func contentPoint(for point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x + offset.x) / scale, y: (point.y + offset.y) / scale)
    }
}

/// Zoom y desplazamiento nativos de iOS (`UIScrollView`), como en Fotos: pellizcar para ampliar,
/// arrastrar con uno o dos dedos y doble toque. Con gestos de SwiftUI, mantener pulsado competía
/// con arrastrar y había que apretar antes de mover la foto (04/11/2026). Mantener pulsado sin
/// moverse sigue enseñando el original, porque aquí iOS distingue los dos gestos.
struct ZoomableScrollView<Content: View>: UIViewRepresentable {
    let size: CGSize
    let zoomState: PhotoZoomState
    /// Falso mientras se dibuja el recuadro: la foto se queda quieta.
    let isEnabled: Bool
    let onPressingChanged: (Bool) -> Void
    @ViewBuilder let content: Content

    private static var maximumZoom: CGFloat { 6 }
    private static var doubleTapZoom: CGFloat { 2.5 }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            hosting: UIHostingController(rootView: content),
            zoomState: zoomState,
            onPressingChanged: onPressingChanged
        )
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = Self.maximumZoom
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.backgroundColor = .clear

        let hosted = context.coordinator.hosting
        hosted.safeAreaRegions = []
        hosted.view.backgroundColor = .clear
        scrollView.addSubview(hosted.view)

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pressed(_:)))
        press.minimumPressDuration = 0.3
        scrollView.addGestureRecognizer(press)
        context.coordinator.extraGestures = [doubleTap, press]
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.hosting.rootView = content
        coordinator.onPressingChanged = onPressingChanged
        scrollView.isScrollEnabled = isEnabled
        scrollView.pinchGestureRecognizer?.isEnabled = isEnabled
        coordinator.extraGestures.forEach { $0.isEnabled = isEnabled }
        // Primera vez o al girar el móvil: la foto ocupa otro hueco, se vuelve sin zoom.
        if coordinator.lastSize != size {
            coordinator.lastSize = size
            scrollView.zoomScale = 1
            coordinator.hosting.view.frame = CGRect(origin: .zero, size: size)
            scrollView.contentSize = size
            scrollView.contentOffset = .zero
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let hosting: UIHostingController<Content>
        let zoomState: PhotoZoomState
        var onPressingChanged: (Bool) -> Void
        var extraGestures: [UIGestureRecognizer] = []
        var lastSize: CGSize?

        init(
            hosting: UIHostingController<Content>,
            zoomState: PhotoZoomState,
            onPressingChanged: @escaping (Bool) -> Void
        ) {
            self.hosting = hosting
            self.zoomState = zoomState
            self.onPressingChanged = onPressingChanged
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            hosting.view
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            save(scrollView)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            save(scrollView)
        }

        private func save(_ scrollView: UIScrollView) {
            zoomState.scale = scrollView.zoomScale
            zoomState.offset = scrollView.contentOffset
        }

        @objc func doubleTapped(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView = recognizer.view as? UIScrollView else { return }
            if scrollView.zoomScale > 1 {
                scrollView.setZoomScale(1, animated: true)
                return
            }
            let point = recognizer.location(in: hosting.view)
            let width = scrollView.bounds.width / ZoomableScrollView.doubleTapZoom
            let height = scrollView.bounds.height / ZoomableScrollView.doubleTapZoom
            scrollView.zoom(
                to: CGRect(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height),
                animated: true
            )
        }

        @objc func pressed(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began: onPressingChanged(true)
            case .ended, .cancelled, .failed: onPressingChanged(false)
            default: break
            }
        }
    }
}
