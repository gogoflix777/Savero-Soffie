import CoreLocation
import SwiftUI
import UIKit

// MARK: - Zenly × Citymapper Multimodal "Go Mode" Sheet (Unslopped: 4pt grid, quiet chrome, 400–600 weights, zero glows)

struct GoModeTarget: Equatable {
    let label: String
    let coordinate: CLLocationCoordinate2D
    let isPartner: Bool
    let fallbackAddress: String?

    static func == (lhs: GoModeTarget, rhs: GoModeTarget) -> Bool {
        lhs.label == rhs.label
            && lhs.isPartner == rhs.isPartner
            && abs(lhs.coordinate.latitude - rhs.coordinate.latitude) < 0.00001
            && abs(lhs.coordinate.longitude - rhs.coordinate.longitude) < 0.00001
    }
}

struct ZenlyGoModeSheetView: View {
    let target: GoModeTarget
    let bundle: MultimodalRouteBundle?
    let isLoading: Bool
    @Binding var selectedMode: OtwTravelMode
    @Binding var selectedRouteIndex: Int
    @Binding var showJourneySteps: Bool
    let isAlreadyActiveOtw: Bool
    let partnerDisplayName: String

    let onStartOtw: (RouteSnapshot) -> Void
    let onStopOtw: () -> Void
    let onSelectRouteIndex: (Int) -> Void

    private var theme: ThemeEngine { ThemeEngine.shared }

    private var modeRoutes: [RouteSnapshot] {
        bundle?.routesByMode[selectedMode] ?? []
    }

    private var selectedRoute: RouteSnapshot? {
        guard !modeRoutes.isEmpty else { return nil }
        let idx = modeRoutes.indices.contains(selectedRouteIndex) ? selectedRouteIndex : 0
        return modeRoutes[idx]
    }

    private var availableModes: [OtwTravelMode] {
        var list: [OtwTravelMode] = [.twoWheeler, .drive, .walk]
        if let transit = bundle?.routesByMode[.transit], !transit.isEmpty {
            list.append(.transit)
        }
        return list
    }

    var body: some View {
        let _ = theme.palette
        VStack(spacing: 12) {
            // 1. Quiet Handle (4pt tall)
            Capsule()
                .fill(theme.secondaryInk.opacity(0.28))
                .frame(width: 36, height: 4)
                .onTapGesture {
                    guard selectedRoute?.steps.isEmpty == false else { return }
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.22)) {
                        showJourneySteps.toggle()
                    }
                }

            // 2. Calm Distance + Address Header (Sentence case, tabular figures, quiet external map menu)
            headerRow

            // 3. Multimodal Transport Tiles (Nested radius 12 inside 24 card with 12 padding)
            transportModeRow

            // 4. Route Options OR Step-by-Step Instructions
            if isLoading && modeRoutes.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(theme.secondaryInk)
                    Text(AppStrings.t("Mencari rute...", en: "Finding routes..."))
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(theme.secondaryInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else if showJourneySteps, let route = selectedRoute {
                journeyStepsSection(route)
            } else if !modeRoutes.isEmpty {
                routeOptionsSection
            }

            // Quiet 1-line note ONLY if Google Routes API v2 returned a disabled/403 status
            if let warn = bundle?.googleWarning,
               !(bundle?.usedGoogleRoutes ?? false),
               warn.lowercased().contains("not been used") || warn.lowercased().contains("disabled") || warn.contains("403") {
                Text(AppStrings.t("Menggunakan Apple Maps · aktifkan Routes API di Google Cloud untuk rute khusus motor", en: "Using Apple Maps · enable Routes API in Google Cloud for 2-wheeler routes"))
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(theme.secondaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(1)
            }

            // 5. Primary & Cancel Action Bar
            actionBar
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .liquidGlassCard(cornerRadius: 24)
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    guard selectedRoute?.steps.isEmpty == false else { return }
                    if value.translation.height < -32 && !showJourneySteps {
                        Haptics.selection()
                        withAnimation(.easeOut(duration: 0.22)) { showJourneySteps = true }
                    } else if value.translation.height > 32 && showJourneySteps {
                        Haptics.selection()
                        withAnimation(.easeOut(duration: 0.22)) { showJourneySteps = false }
                    }
                }
        )
    }

    // MARK: - Subviews

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let route = selectedRoute {
                    HStack(spacing: 8) {
                        Text("\(SmartLocationEngine.formatDistanceKm(route.distanceMeters)) \(AppStrings.t("dari kamu", en: "from you"))")
                            .font(.system(size: 16, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)

                        HStack(spacing: 4) {
                            Circle()
                                .fill(trafficColor(for: route.trafficLevel))
                                .frame(width: 6, height: 6)
                            Text(route.trafficDelayMinutes >= 2
                                 ? "\(route.trafficLevel.label) +\(route.trafficDelayMinutes) mnt"
                                 : route.trafficLevel.label)
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                } else {
                    Text(target.label)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                }

                Text(bundle?.destinationAddress ?? target.fallbackAddress ?? target.label)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Menu {
                Button {
                    openInGoogleMaps()
                } label: {
                    Label(AppStrings.t("Buka di Google Maps", en: "Open in Google Maps"), systemImage: "map")
                }

                Button {
                    openInAppleMaps()
                } label: {
                    Label(AppStrings.t("Buka di Apple Maps", en: "Open in Apple Maps"), systemImage: "location.north")
                }
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .frame(width: 36, height: 36)
                    .background(theme.surface2.opacity(0.85), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(theme.ink.opacity(0.08), lineWidth: 0.75)
                    )
            }
        }
        .padding(.horizontal, 4)
    }

    private var transportModeRow: some View {
        HStack(spacing: 8) {
            ForEach(availableModes) { mode in
                let isSelected = selectedMode == mode
                let firstRoute = bundle?.routesByMode[mode]?.first
                let etaText = firstRoute.map { SmartLocationEngine.formatDurationMinutes($0.etaMinutes) } ?? "—"

                Button {
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedMode = mode
                        selectedRouteIndex = 0
                        showJourneySteps = false
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: mode.systemImage)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(isSelected ? theme.accentInk : theme.secondaryInk)

                        Text(etaText)
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(isSelected ? theme.accentInk : theme.ink)
                            .lineLimit(1)

                        Text(mode.label)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(isSelected ? theme.accentInk.opacity(0.85) : theme.secondaryInk)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        isSelected ? theme.accent : theme.surface2.opacity(0.70),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isSelected ? Color.white.opacity(0.18) : theme.ink.opacity(0.08),
                                lineWidth: 0.75
                            )
                    )
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))
            }
        }
    }

    private var routeOptionsSection: some View {
        VStack(spacing: 8) {
            HStack {
                Text(AppStrings.t("Pilihan rute", en: "Routes"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)

                Spacer()

                if let steps = selectedRoute?.steps, !steps.isEmpty {
                    Button {
                        Haptics.selection()
                        withAnimation(.easeOut(duration: 0.20)) { showJourneySteps = true }
                    } label: {
                        HStack(spacing: 4) {
                            Text(AppStrings.t("Langkah (\(steps.count))", en: "Steps (\(steps.count))"))
                                .font(.system(size: 12, weight: .medium))
                            Image(systemName: "chevron.up")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)

            VStack(spacing: 4) {
                ForEach(Array(modeRoutes.prefix(3).enumerated()), id: \.element.id) { idx, route in
                    let isSelected = idx == (modeRoutes.indices.contains(selectedRouteIndex) ? selectedRouteIndex : 0)
                    Button {
                        Haptics.selection()
                        onSelectRouteIndex(idx)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(route.summary.isEmpty ? AppStrings.t("Rute \(idx + 1)", en: "Route \(idx + 1)") : route.summary)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)

                                HStack(spacing: 6) {
                                    Text(SmartLocationEngine.formatDistanceKm(route.distanceMeters))
                                        .font(.system(size: 12, weight: .regular).monospacedDigit())
                                        .foregroundStyle(theme.secondaryInk)
                                    Circle()
                                        .fill(trafficColor(for: route.trafficLevel))
                                        .frame(width: 5, height: 5)
                                    Text(route.trafficLevel.label)
                                        .font(.system(size: 12, weight: .regular))
                                        .foregroundStyle(theme.secondaryInk)
                                }
                            }

                            Spacer(minLength: 8)

                            Text(SmartLocationEngine.formatDurationMinutes(route.etaMinutes))
                                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                .foregroundStyle(isSelected ? theme.accent : theme.ink)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                        .background(
                            isSelected ? theme.surface2 : theme.surface2.opacity(0.38),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    isSelected ? theme.accent.opacity(0.55) : theme.ink.opacity(0.06),
                                    lineWidth: isSelected ? 1.0 : 0.75
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func journeyStepsSection(_ route: RouteSnapshot) -> some View {
        VStack(spacing: 8) {
            HStack {
                Button {
                    Haptics.selection()
                    withAnimation(.easeOut(duration: 0.20)) { showJourneySteps = false }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .medium))
                        Text(AppStrings.t("Pilihan rute", en: "Routes"))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)

                Spacer()

                Text("\(SmartLocationEngine.formatDistanceKm(route.distanceMeters)) · \(SmartLocationEngine.formatDurationMinutes(route.etaMinutes))")
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)

            ScrollView(showsIndicators: true) {
                LazyVStack(spacing: 4) {
                    ForEach(Array(route.steps.enumerated()), id: \.element.id) { idx, step in
                        HStack(spacing: 8) {
                            Image(systemName: step.maneuverSymbol)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(idx == 0 ? theme.accent : theme.secondaryInk)
                                .frame(width: 24, height: 24)

                            Text(step.instruction)
                                .font(.system(size: 13, weight: .regular))
                                .foregroundStyle(theme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)

                            if step.distanceMeters >= 15 {
                                Text(SmartLocationEngine.formatDistanceKm(step.distanceMeters))
                                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                                    .foregroundStyle(theme.secondaryInk)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(minHeight: 40)
                        .background(theme.surface2.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .frame(maxHeight: 192)
        }
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            if let route = selectedRoute {
                Button {
                    Haptics.tap()
                    onStartOtw(route)
                } label: {
                    Text(isAlreadyActiveOtw
                         ? AppStrings.t("Perbarui OTW", en: "Update OTW")
                         : AppStrings.t("Mulai OTW", en: "Start OTW"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))
            }

            if isAlreadyActiveOtw {
                Button {
                    Haptics.tap()
                    onStopOtw()
                } label: {
                    Text(AppStrings.t("Batalkan OTW", en: "Cancel OTW"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(SemanticPalette.destructive, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))
            }
        }
    }

    // MARK: - Helpers

    private func trafficColor(for level: RouteTrafficLevel) -> Color {
        switch level {
        case .smooth: return SemanticPalette.trafficSmooth
        case .moderate: return SemanticPalette.trafficModerate
        case .heavy: return SemanticPalette.trafficHeavy
        }
    }

    private func openInGoogleMaps() {
        let lat = target.coordinate.latitude
        let lng = target.coordinate.longitude
        let modeFlag = selectedMode.googleMapsDirFlag
        if let appURL = URL(string: "comgooglemaps://?daddr=\(lat),\(lng)&directionsmode=\(modeFlag)"),
           UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let webURL = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(lat),\(lng)&travelmode=\(modeFlag)") {
            UIApplication.shared.open(webURL)
        }
    }

    private func openInAppleMaps() {
        let lat = target.coordinate.latitude
        let lng = target.coordinate.longitude
        let dirFlag = selectedMode.appleMapsDirFlag
        if let url = URL(string: "http://maps.apple.com/?daddr=\(lat),\(lng)&dirflg=\(dirFlag)") {
            UIApplication.shared.open(url)
        }
    }
}
