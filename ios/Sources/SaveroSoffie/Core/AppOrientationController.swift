import SwiftUI
import UIKit

// MARK: - Dynamic Interface Orientation Controller (Portrait-Locked App + Guaranteed Fullscreen Landscape)

@MainActor
final class AppOrientationController {
    static let shared = AppOrientationController()

    private(set) var orientationMask: UIInterfaceOrientationMask = .portrait
    private var isCinemaLandscapeEnabled = false
    private var pendingRotationTask: Task<Void, Never>?
    private var relaxMaskTask: Task<Void, Never>?

    private init() {}

    /// Enables landscape rotation strictly while the Cinema Watch Page is active,
    /// keeping Chat, Map, Us, Music, and Agenda cleanly locked to Portrait.
    func setCinemaLandscapeAllowed(_ allowed: Bool) {
        isCinemaLandscapeEnabled = allowed
        relaxMaskTask?.cancel()
        relaxMaskTask = nil

        let target: UIInterfaceOrientationMask = allowed ? .allButUpsideDown : .portrait
        orientationMask = target
        scheduleOrientationSync(
            requestedMask: allowed ? nil : .portrait,
            relaxToAllAfterSettle: false
        )
    }

    /// Programmatically rotates between Landscape Fullscreen and Portrait Watch Page.
    /// Temporarily narrows `orientationMask` to the requested orientation so iOS 18 honors
    /// the Fullscreen button 100% of the time even when Control Center Portrait Lock is enabled,
    /// then relaxes back to `.allButUpsideDown` after rotation settles so physical tilting works too.
    func requestOrientation(_ mask: UIInterfaceOrientationMask) {
        relaxMaskTask?.cancel()
        relaxMaskTask = nil

        if mask == .landscapeRight || mask == .landscapeLeft || mask == .landscape {
            isCinemaLandscapeEnabled = true
            orientationMask = .landscape
        } else if mask == .portrait {
            orientationMask = .portrait
        } else {
            orientationMask = mask
        }

        scheduleOrientationSync(
            requestedMask: mask,
            relaxToAllAfterSettle: isCinemaLandscapeEnabled
        )
    }

    private func scheduleOrientationSync(
        requestedMask: UIInterfaceOrientationMask?,
        relaxToAllAfterSettle: Bool
    ) {
        pendingRotationTask?.cancel()
        pendingRotationTask = Task { @MainActor [weak self] in
            // Let any in-flight SwiftUI layout/button transaction settle cleanly first
            await Task.yield()
            guard !Task.isCancelled, let self else { return }

            self.notifySupportedOrientationsChanged()

            if let mask = requestedMask, let scene = self.activeWindowScene() {
                try? await Task.sleep(for: .milliseconds(24))
                guard !Task.isCancelled else { return }
                let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
                scene.requestGeometryUpdate(preferences, errorHandler: nil)
            }

            if relaxToAllAfterSettle && self.isCinemaLandscapeEnabled {
                self.relaxMaskTask?.cancel()
                self.relaxMaskTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(550))
                    guard !Task.isCancelled, let self, self.isCinemaLandscapeEnabled else { return }
                    self.orientationMask = .allButUpsideDown
                    self.notifySupportedOrientationsChanged()
                }
            }
        }
    }

    private func notifySupportedOrientationsChanged() {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }

    private func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }
}

// MARK: - AppDelegate Adaptor for Dynamic Orientation Mask

@MainActor
final class AppOrientationDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        AppOrientationController.shared.orientationMask
    }
}
