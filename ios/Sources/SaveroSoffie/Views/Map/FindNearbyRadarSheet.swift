import CoreLocation
import Observation
import SwiftUI

// MARK: - Apple Find My Inspired Live Compass Radar ("Cari Dekat" — CLHeading + Live GPS Bearing + Haptic Lock)

@MainActor
@Observable
private final class CompassHeadingTracker: NSObject, CLLocationManagerDelegate {
    var headingDegrees: Double = 0
    var hasHeading: Bool = false
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.headingFilter = 2
    }

    func start() {
        guard CLLocationManager.headingAvailable() else { return }
        manager.startUpdatingHeading()
    }

    func stop() {
        manager.stopUpdatingHeading()
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let deg = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        guard deg.isFinite else { return }
        Task { @MainActor in
            self.headingDegrees = deg
            self.hasHeading = true
        }
    }
}

struct FindNearbyRadarSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let targetProfile: CoupleProfile
    let onOpenOtw: () -> Void

    @State private var compass = CompassHeadingTracker()
    @State private var wasAligned = false

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var locEngine: SmartLocationEngine { SmartLocationEngine.shared }

    private var targetName: String {
        store.displayName(for: targetProfile)
    }

    private var myCoordinate: CLLocationCoordinate2D? {
        locEngine.currentLocation?.coordinate
            ?? store.liveLocations[store.activeProfile].map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
    }

    private var targetCoordinate: CLLocationCoordinate2D? {
        store.liveLocations[targetProfile].map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
    }

    private var distanceMeters: Double? {
        guard let a = myCoordinate, let b = targetCoordinate else { return nil }
        return CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    private var targetBearing: Double {
        guard let a = myCoordinate, let b = targetCoordinate else { return 0 }
        return SmartLocationEngine.bearingDegrees(from: a, to: b)
    }

    private var relativeAngle: Double {
        let raw = (targetBearing - compass.headingDegrees).truncatingRemainder(dividingBy: 360)
        return raw < 0 ? raw + 360 : raw
    }

    private var signedOffsetDegrees: Double {
        relativeAngle > 180 ? relativeAngle - 360 : relativeAngle
    }

    private var isAligned: Bool {
        compass.hasHeading && abs(signedOffsetDegrees) <= 14
    }

    private var guidanceText: String {
        if let d = distanceMeters, d <= 18 {
            return AppStrings.t("Tepat di dekatmu", en: "Right next to you")
        }
        guard compass.hasHeading else {
            return AppStrings.t("Kalibrasi kompas...", en: "Calibrating compass...")
        }
        let s = signedOffsetDegrees
        if abs(s) <= 14 { return AppStrings.t("Lurus ke depan", en: "Straight ahead") }
        if s > 14 && s < 65 { return AppStrings.t("Sedikit ke kanan", en: "Slightly right") }
        if s >= 65 && s <= 135 { return AppStrings.t("Ke arah kanan", en: "To your right") }
        if s < -14 && s > -65 { return AppStrings.t("Sedikit ke kiri", en: "Slightly left") }
        if s <= -65 && s >= -135 { return AppStrings.t("Ke arah kiri", en: "To your left") }
        return AppStrings.t("Di belakangmu", en: "Behind you")
    }

    var body: some View {
        let _ = theme.palette
        let accentHighlight = isAligned ? SemanticPalette.success : theme.accent

        NavigationStack {
            VStack(spacing: 24) {
                Spacer(minLength: 12)

                // Radar Compass Dial
                ZStack {
                    Circle()
                        .strokeBorder(theme.ink.opacity(0.06), lineWidth: 1)
                        .frame(width: 248, height: 248)

                    Circle()
                        .strokeBorder(theme.ink.opacity(0.09), lineWidth: 1)
                        .frame(width: 176, height: 176)

                    Circle()
                        .fill(accentHighlight.opacity(isAligned ? 0.14 : 0.06))
                        .frame(width: 124, height: 124)
                        .animation(.easeOut(duration: 0.20), value: isAligned)

                    Image(systemName: "arrow.up")
                        .font(.system(size: 56, weight: .semibold))
                        .foregroundStyle(accentHighlight)
                        .rotationEffect(.degrees(relativeAngle))
                        .animation(.easeOut(duration: 0.18), value: relativeAngle)
                }

                // Distance + Direction Readout (Tabular figures, calm hierarchy)
                VStack(spacing: 8) {
                    if let d = distanceMeters {
                        Text(d < 1000 ? "\(Int(round(d))) m" : SmartLocationEngine.formatDistanceKm(d))
                            .font(.system(size: 40, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.ink)
                    } else {
                        Text("—")
                            .font(.system(size: 40, weight: .semibold))
                            .foregroundStyle(theme.secondaryInk)
                    }

                    Text(guidanceText)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(isAligned ? accentHighlight : theme.secondaryInk)

                    Text(store.resolvedLocationLabel(for: targetProfile))
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 12)

                // Footer Actions
                HStack(spacing: 8) {
                    Button {
                        Haptics.tap()
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                            onOpenOtw()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "scooter")
                                .font(.system(size: 14, weight: .medium))
                            Text(AppStrings.t("Lihat Rute OTW", en: "View OTW Route"))
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.97))

                    Button {
                        Haptics.tap()
                        dismiss()
                    } label: {
                        Text(AppStrings.t("Tutup", en: "Done"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 20)
                            .frame(height: 44)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.97))
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity)
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle("\(AppStrings.t("Cari", en: "Find")) \(targetName)")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { compass.start() }
            .onDisappear { compass.stop() }
            .onChange(of: isAligned) { _, aligned in
                if aligned && !wasAligned {
                    Haptics.selection()
                }
                wasAligned = aligned
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .applyAppTheme()
    }
}
