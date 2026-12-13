import UIKit

/// The app stays upright everywhere. Only full-screen focus mode lets it turn sideways,
/// so the phone can stand on its side next to the laptop like a desk clock.
/// iOS's own Rotation Lock still wins: with the lock on, nothing turns.
enum Orientation {
    @MainActor private(set) static var allowed: UIInterfaceOrientationMask = .portrait

    @MainActor static func allowSideways(_ on: Bool) {
        let mask: UIInterfaceOrientationMask = on ? .allButUpsideDown : .portrait
        guard mask != allowed else { return }
        allowed = mask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                var vc = window.rootViewController
                while let c = vc {                                   // root and every presented screen re-ask
                    c.setNeedsUpdateOfSupportedInterfaceOrientations()
                    vc = c.presentedViewController
                }
            }
            if !on { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in } }
        }
    }
}

/// Only here to answer "which ways may the app turn?".
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Orientation.allowed
    }
}
