import CoreLocation
import SwiftUI

// MARK: - Map 2.1 Clean Apple Maps × Find My 3-Detent Draggable Bottom Sheet (Landmarks + Memories + Riwayat OTW)

enum MapSheetDetent: Int, CaseIterable, Sendable {
    case compact = 0
    case medium = 1
    case large = 2
}

enum MapExploreSubTab: Int, CaseIterable, Identifiable {
    case landmarks = 0
    case memories = 1
    case otwHistory = 2

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .landmarks: return AppStrings.t("Landmark 3D", en: "3D Landmarks")
        case .memories: return AppStrings.t("Kenangan", en: "Memories")
        case .otwHistory: return AppStrings.t("Riwayat OTW", en: "OTW History")
        }
    }
}

struct MapDraggableSheetView<PersonContent: View, PinContent: View, LandmarkContent: View>: View {
    @Environment(AppStore.self) private var store

    @Binding var detent: MapSheetDetent
    @Binding var exploreTab: MapExploreSubTab

    let availableHeight: CGFloat
    let selectedProfile: CoupleProfile?
    let selectedPin: MemoryPin?
    let selectedLandmark: KnownPlace?
    let selectedPlace: MapPlaceResult?
    let selectedHistoryTrip: OtwTripRecord?

    let isMyOtwActive: Bool
    let myActiveRoute: RouteSnapshot?
    let activeDestinationLabel: String?
    let activeDestinationCoord: CLLocationCoordinate2D?
    let activeDestinationIsPartner: Bool

    let onTapAvatarFly: (CoupleProfile) -> Void
    let onClearSelectedPlace: () -> Void
    let onOpenOtwToPlace: (MapPlaceResult) -> Void
    let onSavePlaceAsLandmark: (MapPlaceResult) -> Void
    let onSavePlaceAsMemory: (MapPlaceResult) -> Void
    let onOpenGoogleMaps: (CLLocationCoordinate2D, String) -> Void
    let onOpenOtwToPartner: () -> Void
    let onTapActiveOtwCard: () -> Void
    let onStopActiveOtw: () -> Void
    let onFrameActiveRoute: () -> Void
    let onStartReplay: () -> Void
    let onTapExploreLandmark: (KnownPlace) -> Void
    let onTapExploreMemory: (MemoryPin) -> Void
    let onSelectHistoryTrip: (OtwTripRecord) -> Void
    let onClearHistoryTrip: () -> Void
    let onFrameHistoryTrip: (OtwTripRecord) -> Void
    let onDeleteHistoryTrip: (OtwTripRecord) -> Void
    let onAddLandmark: () -> Void
    let onAddMemoryPin: () -> Void
    let distanceTextFor: (Double, Double) -> String?

    @ViewBuilder let personPeekContent: (CoupleProfile) -> PersonContent
    @ViewBuilder let memoryPeekContent: (MemoryPin) -> PinContent
    @ViewBuilder let landmarkPeekContent: (KnownPlace) -> LandmarkContent

    @GestureState private var dragTranslation: CGFloat = 0

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var locEngine: SmartLocationEngine { SmartLocationEngine.shared }
    private var weatherStore: MapWeatherSolarStore { MapWeatherSolarStore.shared }

    private func targetHeight(for d: MapSheetDetent) -> CGFloat {
        switch d {
        case .compact: return 118
        case .medium: return max(276, min(396, availableHeight * 0.46))
        case .large: return max(448, availableHeight * 0.78)
        }
    }

    var body: some View {
        let _ = theme.palette

        if let trip = selectedHistoryTrip {
            historyTripPeekCard(trip)
        } else if let profile = selectedProfile {
            personPeekContent(profile)
        } else if let pin = selectedPin {
            memoryPeekContent(pin)
        } else if let place = selectedLandmark {
            landmarkPeekContent(place)
        } else if let place = selectedPlace {
            selectedPlacePeekCard(place)
        } else {
            let baseH = targetHeight(for: detent)
            let liveH = max(108, min(availableHeight * 0.82, baseH - dragTranslation))

            VStack(spacing: 0) {
                // Smooth swipeable handle to expand between Compact, Medium & Large
                VStack(spacing: 6) {
                    Capsule()
                        .fill(theme.secondaryInk.opacity(0.35))
                        .frame(width: 38, height: 4.5)
                        .padding(.top, 8)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .highPriorityGesture(sheetDragGesture)
                .onTapGesture {
                    Haptics.selection()
                    withAnimation(GraviMotion.drag) {
                        detent = detent == .compact ? .medium : (detent == .medium ? .large : .compact)
                    }
                }

                VStack(spacing: 10) {
                    compactCoupleHeaderRow
                        .padding(.horizontal, 12)
                        .padding(.top, 4)

                    if detent != .compact {
                        Divider().overlay(theme.separator)
                            .padding(.horizontal, 12)
                        expandedExploreBody
                    }
                }
                .padding(.bottom, 10)
            }
            .frame(height: liveH, alignment: .top)
            .clipped()
            .liquidGlassCard(cornerRadius: 24, tint: locEngine.isTogetherNow ? theme.accent : nil)
            .animation(GraviMotion.drag, value: detent)
        }
    }

    private var sheetDragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($dragTranslation) { val, state, _ in
                state = val.translation.height
            }
            .onEnded { val in
                let dy = val.predictedEndTranslation.height
                withAnimation(GraviMotion.drag) {
                    if dy < -55 {
                        detent = detent == .compact ? .medium : .large
                    } else if dy > 55 {
                        detent = detent == .large ? .medium : .compact
                    }
                }
                Haptics.selection()
            }
    }

    // MARK: - 1. Compact Header Row (Quick-Fly Avatars + Live Distance / Love Aura / Active OTW with Elapsed Time)

    private var compactCoupleHeaderRow: some View {
        HStack(spacing: 10) {
            if isMyOtwActive {
                activeOtwStrip
            } else if locEngine.isTogetherNow {
                togetherLoveAuraStrip
            } else {
                // Quick-Fly Partner & Me Avatars
                HStack(spacing: 6) {
                    ForEach([store.activeProfile.partner, store.activeProfile], id: \.self) { profile in
                        let w = weatherStore.weather(for: profile)
                        let rec = store.liveLocations[profile]
                        Button {
                            Haptics.tap()
                            onTapAvatarFly(profile)
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                BundledImage(store.latestMood(for: profile).bundledHeadAssetName(for: profile))
                                    .scaledToFit()
                                    .frame(width: 36, height: 36)
                                    .padding(2)
                                    .background(theme.surface2, in: Circle())
                                    .overlay(
                                        Circle().strokeBorder(
                                            profile == .soffie ? theme.accent : SemanticPalette.partnerSaveroBlue,
                                            lineWidth: 1.6
                                        )
                                    )

                                if let sym = w?.symbolName {
                                    Image(systemName: sym)
                                        .font(.system(size: 9, weight: .bold))
                                        .symbolRenderingMode(.multicolor)
                                        .padding(2.5)
                                        .background(theme.surface, in: Circle())
                                        .offset(x: 3, y: 2)
                                } else if let bat = rec?.batteryPct, bat <= 20 {
                                    Circle()
                                        .fill(SemanticPalette.batteryCritical)
                                        .frame(width: 9, height: 9)
                                        .overlay(Circle().strokeBorder(.white, lineWidth: 1))
                                }
                            }
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.94))
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    if let partnerTrip = store.activeOtwTrip(for: store.activeProfile.partner) {
                        HStack(spacing: 5) {
                            Circle().fill(SemanticPalette.trafficSmooth).frame(width: 6, height: 6)
                            Text("\(store.partnerDisplayName) OTW · \(partnerTrip.formattedDuration)")
                                .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                        }
                        Text("\(AppStrings.t("Ke", en: "To")) \(partnerTrip.destinationLabel)")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    } else if let m = store.coupleDistanceAndEtaText {
                        Text("\(m.distance) · \(SmartLocationEngine.formatDurationMinutes(m.etaMinutes))")
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text("\(store.partnerDisplayName): \(store.resolvedLocationLabel(for: store.activeProfile.partner))")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    } else {
                        Text("\(store.visitedFogCells.count) \(AppStrings.t("area terbuka", en: "areas explored"))")
                            .font(.system(size: 14, weight: .semibold).monospacedDigit())
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text("\(store.partnerDisplayName): \(store.resolvedLocationLabel(for: store.activeProfile.partner))")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    Button {
                        Haptics.tap()
                        onOpenOtwToPartner()
                    } label: {
                        Image(systemName: "scooter")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.accentInk)
                            .frame(width: 36, height: 36)
                            .background(theme.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.96))

                    if !store.visiblePins.isEmpty {
                        Button {
                            Haptics.tap()
                            onStartReplay()
                        } label: {
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.ink)
                                .frame(width: 36, height: 36)
                                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.96))
                    }
                }
            }
        }
    }

    private var togetherLoveAuraStrip: some View {
        let isLogged = store.isMyMeetingLockedToday || store.isMutualMeetingToday
        let remainMin = max(1, Int(ceil((180 - locEngine.togetherDwellSeconds) / 60)))
        let progress = isLogged ? 1.0 : min(1.0, max(0.05, locEngine.togetherDwellSeconds / 180.0))

        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(theme.accent.opacity(0.18))
                    .frame(width: 40, height: 40)
                Image(systemName: "heart.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(theme.accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(AppStrings.t("Sedang bersama · \(locEngine.togetherMinutes) mnt", en: "Together · \(locEngine.togetherMinutes) min"))
                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                    .foregroundStyle(theme.ink)

                HStack(spacing: 6) {
                    ProgressView(value: progress)
                        .tint(theme.accent)
                        .frame(width: 58)
                    Text(isLogged
                         ? AppStrings.t("Pertemuan tercatat ✓", en: "Meetup logged ✓")
                         : AppStrings.t("Auto-catat \(remainMin) mnt lagi", en: "Auto-log in \(remainMin)m"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if !store.visiblePins.isEmpty {
                Button {
                    Haptics.tap()
                    onStartReplay()
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))
            }
        }
    }

    private var activeOtwStrip: some View {
        let destLabel = activeDestinationLabel ?? store.partnerDisplayName
        let etaMin = myActiveRoute?.etaMinutes ?? locEngine.activeDestinationEtaMinutes ?? store.liveLocations[store.activeProfile]?.etaMinutes
        let elapsedMin = locEngine.activeOtwElapsedMinutes
        let walkedDist = locEngine.activeTripDistanceMeters > 50
            ? SmartLocationEngine.formatDistanceKm(locEngine.activeTripDistanceMeters)
            : nil

        let subtitle: String = {
            var parts: [String] = []
            if let el = elapsedMin {
                parts.append(AppStrings.t("Jalan \(el) mnt", en: "Elapsed \(el)m"))
            }
            if let eta = etaMin {
                parts.append("ETA \(SmartLocationEngine.formatDurationMinutes(eta))")
            }
            if let d = walkedDist {
                parts.append(d)
            }
            return parts.isEmpty ? AppStrings.t("Ketuk untuk detail rute", en: "Tap for route details") : parts.joined(separator: " · ")
        }()

        return HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: (myActiveRoute?.mode ?? locEngine.activeTravelMode).systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 38, height: 38)
                    .background(theme.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("OTW \(destLabel)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                Haptics.tap()
                onTapActiveOtwCard()
            }

            Spacer(minLength: 4)

            Button {
                Haptics.tap()
                onFrameActiveRoute()
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .frame(width: 34, height: 34)
                    .background(theme.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.95))

            Button {
                Haptics.tap()
                onStopActiveOtw()
            } label: {
                Text(AppStrings.t("Batal", en: "Stop"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(SemanticPalette.destructive, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(GelatinousPressStyle(scale: 0.95))
        }
    }

    // MARK: - 2. Expanded Explore Body (3D Landmarks · Memory Pins · Riwayat OTW)

    private var expandedExploreBody: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    quickChip(icon: "plus.circle.fill", title: AppStrings.t("Landmark 3D", en: "3D Landmark"), tint: theme.accent) {
                        onAddLandmark()
                    }
                    quickChip(icon: "photo.badge.plus", title: AppStrings.t("Pin Kenangan", en: "Memory Pin"), tint: SemanticPalette.pinCafe) {
                        onAddMemoryPin()
                    }
                    if !store.visiblePins.isEmpty {
                        quickChip(icon: "play.circle.fill", title: AppStrings.t("Putar Jejak 3D", en: "3D Replay"), tint: SemanticPalette.destructive) {
                            onStartReplay()
                        }
                    }
                }
                .padding(.horizontal, 12)
            }

            // 3 Browse Sub-Tabs: Landmark 3D | Kenangan | Riwayat OTW
            HStack(spacing: 6) {
                ForEach(MapExploreSubTab.allCases) { tab in
                    let sel = exploreTab == tab
                    Button {
                        Haptics.selection()
                        exploreTab = tab
                    } label: {
                        Text(tab.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(sel ? theme.accentInk : theme.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(sel ? theme.accent : theme.surface2, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)

            ScrollView {
                switch exploreTab {
                case .landmarks:
                    landmarksListView
                case .memories:
                    memoriesGridView
                case .otwHistory:
                    otwHistoryListView
                }
            }
        }
    }

    @ViewBuilder
    private var landmarksListView: some View {
        if store.knownPlaces.isEmpty {
            Text(AppStrings.t("Belum ada landmark 3D. Tekan tahan titik mana pun di peta untuk menyimpan!", en: "No 3D landmarks yet. Long-press anywhere on the map to save!"))
                .font(.system(size: 12.5))
                .foregroundStyle(theme.secondaryInk)
                .multilineTextAlignment(.center)
                .padding(20)
        } else {
            LazyVStack(spacing: 8) {
                ForEach(store.knownPlaces) { place in
                    let kind = ZenlyBuildingKind.resolve(for: place)
                    Button {
                        Haptics.tap()
                        onTapExploreLandmark(place)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: kind.badgeSymbol)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(kind.primaryTint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(place.label)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                let dist = distanceTextFor(place.lat, place.lng)
                                Text("\(place.ownerScope)\(dist.map { " · \($0)" } ?? "")")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(theme.secondaryInk)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.mutedInk)
                        }
                        .padding(10)
                        .background(theme.surface2.opacity(0.75), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    @ViewBuilder
    private var memoriesGridView: some View {
        if store.visiblePins.isEmpty {
            Text(AppStrings.t("Belum ada pin kenangan.", en: "No memory pins yet."))
                .font(.system(size: 12.5))
                .foregroundStyle(theme.secondaryInk)
                .padding(20)
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(store.visiblePins) { pin in
                    let thumb = pin.photos.first.flatMap { store.resolvedPhotoURL(for: $0) }
                    Button {
                        Haptics.tap()
                        onTapExploreMemory(pin)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack(alignment: .topTrailing) {
                                Group {
                                    if let thumb {
                                        CachedRemoteImage(url: thumb, maxPixelSize: 220) { img in
                                            img.resizable().scaledToFill()
                                        } placeholder: {
                                            theme.surface2
                                        }
                                    } else {
                                        ZStack {
                                            pin.category.tintColor.opacity(0.18)
                                            Image(systemName: pin.category.systemImage)
                                                .font(.title3.weight(.bold))
                                                .foregroundStyle(pin.category.tintColor)
                                        }
                                    }
                                }
                                .frame(height: 88)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                if pin.photos.count > 1 {
                                    Text("\(pin.photos.count)")
                                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5.5)
                                        .padding(.vertical, 2)
                                        .background(.black.opacity(0.65), in: Capsule())
                                        .padding(5)
                                }
                            }

                            Text(pin.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                            Text("\(JakartaDate.formatDisplay(pin.date))\(pin.time.map { " · \($0)" } ?? "")")
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(1)
                        }
                        .padding(8)
                        .background(theme.surface2.opacity(0.75), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    @ViewBuilder
    private var otwHistoryListView: some View {
        if store.otwTripHistory.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                    .font(.system(size: 22))
                    .foregroundStyle(theme.mutedInk)
                Text(AppStrings.t("Belum ada riwayat perjalanan OTW. Mulai OTW ke pasangan atau landmark untuk merekam rute & durasi!", en: "No OTW trip history yet. Start an OTW trip to record exact routes & duration!"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.secondaryInk)
                    .multilineTextAlignment(.center)
            }
            .padding(22)
        } else {
            LazyVStack(spacing: 8) {
                ForEach(store.otwTripHistory) { trip in
                    let isSoffie = trip.coupleProfile == .soffie
                    let tint = isSoffie ? theme.accent : SemanticPalette.partnerSaveroBlue
                    let statusColor: Color = trip.isActive
                        ? SemanticPalette.trafficSmooth
                        : (trip.isArrived ? SemanticPalette.success : theme.secondaryInk)
                    let statusLabel: String = trip.isActive
                        ? AppStrings.t("Berjalan", en: "Live")
                        : (trip.isArrived ? AppStrings.t("Sampai", en: "Arrived") : AppStrings.t("Berhenti", en: "Stopped"))

                    Button {
                        Haptics.tap()
                        onSelectHistoryTrip(trip)
                    } label: {
                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(tint.opacity(0.15))
                                    .frame(width: 38, height: 38)
                                Image(systemName: OtwTravelMode(rawValue: trip.travelMode)?.systemImage ?? "scooter")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(tint)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("\(trip.profile) → \(trip.destinationLabel)")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text(statusLabel)
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(statusColor)
                                        .padding(.horizontal, 6.5)
                                        .padding(.vertical, 2)
                                        .background(statusColor.opacity(0.14), in: Capsule())
                                }

                                HStack(spacing: 8) {
                                    Label(trip.formattedDuration, systemImage: "clock.fill")
                                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(theme.accent)

                                    if trip.distanceMeters > 0 {
                                        Text("· \(SmartLocationEngine.formatDistanceKm(Double(trip.distanceMeters)))")
                                            .font(.system(size: 11.5).monospacedDigit())
                                            .foregroundStyle(theme.secondaryInk)
                                    }

                                    Text("· \(trip.formattedClockRange)")
                                        .font(.system(size: 11).monospacedDigit())
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                }

                                if !trip.formattedDateHeader.isEmpty {
                                    Text("\(trip.formattedDateHeader)\(trip.originLabel.isEmpty ? "" : " · dari \(trip.originLabel)")")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(theme.mutedInk)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(10)
                        .background(theme.surface2.opacity(0.8), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    private func quickChip(icon: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.ink)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(theme.surface2, in: Capsule())
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.96))
    }

    // MARK: - 3. Selected OTW Trip History Peek Card (Shows Route Taken, Duration & Distance!)

    private func historyTripPeekCard(_ trip: OtwTripRecord) -> some View {
        let distText = trip.distanceMeters > 0
            ? SmartLocationEngine.formatDistanceKm(Double(trip.distanceMeters))
            : AppStrings.t("—", en: "—")
        let statusLabel = trip.isActive
            ? AppStrings.t("OTW Berjalan", en: "Live OTW")
            : (trip.isArrived ? AppStrings.t("Sampai Tujuan", en: "Arrived") : AppStrings.t("Dihentikan", en: "Stopped"))

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(SemanticPalette.warning.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: OtwTravelMode(rawValue: trip.travelMode)?.systemImage ?? "scooter")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(SemanticPalette.warning)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("\(trip.profile) → \(trip.destinationLabel)")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                    }
                    Text("\(trip.formattedDateHeader) · \(trip.formattedClockRange)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(theme.secondaryInk)
                        .lineLimit(1)
                    if !trip.originLabel.isEmpty {
                        Text("\(AppStrings.t("Dari", en: "From")) \(trip.originLabel) · \(statusLabel)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.mutedInk)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    Haptics.tap()
                    onClearHistoryTrip()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(width: 28, height: 28)
                        .background(theme.surface2, in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Highlight Metrics: Total OTW Duration · Distance · GPS Track Points
            HStack(spacing: 8) {
                metricPill(icon: "clock.fill", label: AppStrings.t("Lama OTW", en: "Duration"), value: trip.formattedDuration)
                metricPill(icon: "road.lanes", label: AppStrings.t("Jarak", en: "Distance"), value: distText)
                metricPill(icon: "point.topleft.down.curvedto.point.bottomright.up", label: AppStrings.t("Titik Rute", en: "Points"), value: "\(max(2, trip.routePoints.count))")
            }

            HStack(spacing: 8) {
                Button {
                    Haptics.tap()
                    onFrameHistoryTrip(trip)
                } label: {
                    Label(AppStrings.t("Fokus Rute", en: "Fit Route"), systemImage: "scope")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.accentInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))

                if !trip.isActive {
                    Button(role: .destructive) {
                        Haptics.tap()
                        onDeleteHistoryTrip(trip)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(SemanticPalette.destructive)
                            .frame(width: 40, height: 36)
                            .background(SemanticPalette.destructive.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 24)
    }

    private func metricPill(icon: String, label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
            }
            Text(value)
                .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                .foregroundStyle(theme.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - 4. Tapped POI / Long-Press Dropped Pin Peek Card

    private func selectedPlacePeekCard(_ place: MapPlaceResult) -> some View {
        let distText = distanceTextFor(place.lat, place.lng)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(theme.accent.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: place.source == .droppedPin ? "mappin.and.ellipse" : "building.2.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(theme.accent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(place.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)

                        Text(place.source.badgeLabel)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.secondaryInk)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.surface2, in: Capsule())
                    }

                    if !place.subtitle.isEmpty {
                        Text(place.subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(2)
                    }

                    if let distText {
                        Label(distText, systemImage: "location")
                            .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.ink.opacity(0.82))
                    }
                }

                Spacer(minLength: 4)

                Button {
                    Haptics.tap()
                    onClearSelectedPlace()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(width: 28, height: 28)
                        .background(theme.surface2, in: Circle())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Button {
                    Haptics.tap()
                    onOpenOtwToPlace(place)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "scooter")
                            .font(.system(size: 13, weight: .semibold))
                        Text("OTW")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(theme.accentInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(theme.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))

                Button {
                    Haptics.tap()
                    onSavePlaceAsLandmark(place)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "building.2.crop.circle")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Landmark")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(theme.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))

                Button {
                    Haptics.tap()
                    onSavePlaceAsMemory(place)
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .frame(width: 38, height: 38)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))

                Button {
                    Haptics.tap()
                    onOpenGoogleMaps(place.coordinate, place.name)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .frame(width: 38, height: 38)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.96))
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 24)
    }
}
