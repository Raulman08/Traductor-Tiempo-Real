import UIKit

/// Qué orientaciones permite la app en cada momento. La app es solo vertical; la cámara
/// ("Traducir con la cámara") también en horizontal: con el móvil girado, el texto llegaba de lado
/// y no se reconocía (03/11/2026). El Info.plist declara las tres orientaciones y esto restringe
/// a vertical salvo en la cámara.
@MainActor
enum OrientationLock {
    private(set) static var mask: UIInterfaceOrientationMask = .portrait

    static func set(_ newMask: UIInterfaceOrientationMask) {
        mask = newMask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        // Al volver a vertical, girar ya (si no, se quedaría en horizontal hasta mover el móvil).
        if newMask == .portrait {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        }
    }
}

/// Solo para decirle a iOS las orientaciones permitidas (`OrientationLock`).
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}
