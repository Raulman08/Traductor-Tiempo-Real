import SwiftUI
import VisionKit

/// "Traducir con la cámara" (03/11/2026, estilo Google Lens): apuntar a un cartel, un menú o una
/// etiqueta y ver la traducción al idioma principal encima del texto original. En vivo
/// (`LiveTextScannerView`) o con la imagen congelada (botón de captura →
/// `CapturedPhotoTranslationView`). Todo en el iPhone: el idioma de cada texto se detecta solo
/// (`CameraTextTranslator`).
///
/// Ajustes tras la primera prueba (03/11/2026): gira en horizontal (`OrientationLock`; el resto
/// de la app sigue en vertical), recuadro en vivo (solo se lee lo de dentro) y, en la foto, zoom y
/// "Seleccionar" para traducir un trozo.
struct CameraTranslateView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var translator = CameraTextTranslator()
    @State private var controller = LiveScannerController()
    @State private var captured: UIImage?
    @State private var isCapturing = false
    /// En vivo: solo leer lo que cae dentro del recuadro del centro.
    @State private var usesFrame = false
    /// En la foto: dibujar un recuadro para traducir ese trozo.
    @State private var isSelecting = false

    /// Necesita un iPhone con A12 o más nuevo y permiso de cámara.
    private var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let captured {
                CapturedPhotoTranslationView(image: captured, translator: translator, isSelecting: $isSelecting)
            } else if isAvailable {
                GeometryReader { geometry in
                    let frame = Self.frameRect(in: geometry.size)
                    ZStack {
                        LiveTextScannerView(translator: translator, controller: controller)
                        if usesFrame {
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(.white, lineWidth: 3)
                                .frame(width: frame.width, height: frame.height)
                                .position(x: frame.midX, y: frame.midY)
                                .allowsHitTesting(false)
                        }
                    }
                    // El recuadro, en las mismas coordenadas que la cámara (también al girar).
                    .onChange(of: usesFrame, initial: true) {
                        controller.setRegion(usesFrame ? frame : nil)
                    }
                    .onChange(of: geometry.size) {
                        controller.setRegion(usesFrame ? Self.frameRect(in: geometry.size) : nil)
                    }
                }
                .ignoresSafeArea()
            } else {
                ContentUnavailableView(
                    "La cámara no está disponible",
                    systemImage: "camera.badge.ellipsis",
                    description: Text("Da permiso a la cámara en Ajustes → Apps → Traductor, o este iPhone no puede leer texto con la cámara.")
                )
                .foregroundStyle(.white)
            }
        }
        .overlay(alignment: .top) { topBar }
        .overlay(alignment: .bottom) { bottomBar }
        .onAppear { OrientationLock.set(.allButUpsideDown) }
        .onDisappear { OrientationLock.set(.portrait) }
    }

    /// El recuadro del modo en vivo: centrado, ancho y bajo (una línea o un párrafo corto).
    private static func frameRect(in size: CGSize) -> CGRect {
        let landscape = size.width > size.height
        let width = size.width * (landscape ? 0.6 : 0.85)
        let height = size.height * (landscape ? 0.4 : 0.22)
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                if captured != nil {
                    captured = nil
                    isSelecting = false
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: captured != nil ? "chevron.left" : "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .accessibilityLabel(captured != nil ? String(localized: "Volver a la cámara") : String(localized: "Cerrar"))
            Spacer()
            if captured != nil {
                Button {
                    isSelecting.toggle()
                } label: {
                    Label(isSelecting ? String(localized: "Ver todo") : String(localized: "Seleccionar"), systemImage: isSelecting ? "photo" : "selection.pin.in.out")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            } else if isAvailable {
                Button {
                    usesFrame.toggle()
                } label: {
                    Label(usesFrame ? String(localized: "Toda la imagen") : String(localized: "Recuadro"), systemImage: usesFrame ? "viewfinder" : "rectangle.dashed")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
            Label("A \(ConversationLanguage.mine.name)", systemImage: "translate")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var bottomBar: some View {
        if captured == nil && isAvailable {
            VStack(spacing: 10) {
                Text(usesFrame
                     ? String(localized: "Pon el texto dentro del recuadro. Captura para verlo quieto.")
                     : String(localized: "Apunta a un texto: la traducción sale encima. Captura para verla quieta."))
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                Button {
                    Task { await capture() }
                } label: {
                    Circle()
                        .strokeBorder(.white, lineWidth: 4)
                        .frame(width: 72, height: 72)
                        .overlay {
                            if isCapturing {
                                ProgressView().tint(.white)
                            }
                        }
                }
                .disabled(isCapturing)
                .accessibilityLabel("Capturar y traducir")
            }
            .padding(.bottom, 24)
        }
    }

    private func capture() async {
        isCapturing = true
        defer { isCapturing = false }
        captured = await controller.capturePhoto()
    }
}
