import SwiftUI
import VisionKit

/// "Traducir con la cámara" (03/11/2026, estilo Google Lens): apuntar a un cartel, un menú o una
/// etiqueta y ver la traducción al idioma principal encima del texto original. En vivo
/// (`LiveTextScannerView`) o con la imagen congelada (botón de captura →
/// `CapturedPhotoTranslationView`). Todo en el iPhone: el idioma de cada texto se detecta solo
/// (`CameraTextTranslator`).
struct CameraTranslateView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var translator = CameraTextTranslator()
    @State private var controller = LiveScannerController()
    @State private var captured: UIImage?
    @State private var isCapturing = false

    /// Necesita un iPhone con A12 o más nuevo y permiso de cámara.
    private var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let captured {
                CapturedPhotoTranslationView(image: captured, translator: translator)
            } else if isAvailable {
                LiveTextScannerView(translator: translator, controller: controller)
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
    }

    private var topBar: some View {
        HStack {
            Button {
                if captured != nil {
                    captured = nil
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
                Text("Apunta a un texto: la traducción sale encima. Captura para verla quieta.")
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
