import Foundation
import Observation

// MARK: - Device Thermal & Low-Power Monitor (Protects iPhone XR A12 & iPhone 13 A15 Battery & Thermals)

@MainActor
@Observable
final class ThermalGuard {
    static let shared = ThermalGuard()

    private(set) var thermalState: ProcessInfo.ThermalState
    private(set) var isLowPowerModeEnabled: Bool

    private var thermalObserver: NSObjectProtocol?
    private var powerObserver: NSObjectProtocol?

    private init() {
        thermalState = ProcessInfo.processInfo.thermalState
        isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled

        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            let next = ProcessInfo.processInfo.thermalState
            Task { @MainActor in
                self?.thermalState = next
            }
        }

        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            let next = ProcessInfo.processInfo.isLowPowerModeEnabled
            Task { @MainActor in
                self?.isLowPowerModeEnabled = next
            }
        }
    }

    /// True when device is getting noticeably warm (`.serious` / `.critical`) or Low Power Mode is active.
    var isConstrained: Bool {
        isLowPowerModeEnabled || thermalState == .serious || thermalState == .critical
    }

    /// True when the OS signals severe thermal pressure — pause decorative animations entirely.
    var isCritical: Bool {
        thermalState == .critical
    }

    /// Recommended frame interval for continuous decorative animations (e.g., idle heart/chibi/vinyl).
    func animationInterval(normalFps: Double = 60.0, constrainedFps: Double = 24.0) -> Double {
        let fps = isConstrained ? min(normalFps, constrainedFps) : normalFps
        return 1.0 / max(1.0, fps)
    }
}
