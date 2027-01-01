import CoreLocation
import MapKit
import SwiftUI
import UIKit

// MARK: - Tab 2: Map 2.1 — Living 3D Couple Map (Clean Top HUD, Seamless Cloud Fog, OTW Route History, Editable Memories)

private enum PetaActiveSheet: Identifiable {
    case addLandmark(MapPlaceResult?)
    case addMemoryPin(MapPlaceResult?)
    case editMemoryPin(MemoryPin)
    case memoryDetail(MemoryPin)
    case findNearby(CoupleProfile)
    case layers

    var id: String {
        switch self {
        case .addLandmark(let p): return "add-landmark-\(p?.id ?? "blank")"
        case .addMemoryPin(let p): return "add-memory-pin-\(p?.id ?? "blank")"
        case .editMemoryPin(let pin): return "edit-memory-\(pin.id)"
        case .memoryDetail(let pin): return "mem-\(pin.id)"
        case .findNearby(let p): return "radar-\(p.rawValue)"
        case .layers: return "map-layers"
        }
    }
}

struct PetaHubView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.isSceneTimelineActive) private var isTimelineActive

    // Map Display & 3D State (Default Clean Canvas + 3D Camera)
    @State private var layerMode: MapLayerMode = .all
    @State private var mapStyleIndex: Int = 0
    @State private var is3DMode: Bool = true
    @State private var fogDisplayMode: MapFogDisplayMode = .clean
    @State private var sheetDetent: MapSheetDetent = .compact
    @State private var exploreTab: MapExploreSubTab = .landmarks

    // Selection & Contextual Peek State
    @State private var selectedPin: MemoryPin?
    @State private var selectedLandmark: KnownPlace?
    @State private var selectedProfile: CoupleProfile?
    @State private var selectedPlace: MapPlaceResult?
    @State private var selectedHistoryTrip: OtwTripRecord?
    @State private var showProfileReplyField: Bool = false
    @State private var profileReplyDraft: String = ""
    @State private var isSendingProfileReply: Bool = false
    @FocusState private var isProfileReplyFocused: Bool
    @State private var activeSheet: PetaActiveSheet?

    // Zenly × Citymapper Go Mode
    @State private var goModeTarget: GoModeTarget?
    @State private var goModeBundle: MultimodalRouteBundle?
    @State private var isLoadingGoRoutes: Bool = false
    @State private var selectedTravelMode: OtwTravelMode = .twoWheeler
    @State private var selectedRouteIndex: Int = 0
    @State private var showJourneySteps: Bool = false
    @State private var goRouteTask: Task<Void, Never>?

    // Camera Commands
    @State private var hasFittedInitialCamera: Bool = false
    @State private var cameraTargetRegion: MKCoordinateRegion?
    @State private var cameraCommandToken: Int = 0
    @State private var camera3DCommand: Map3DCameraCommand?
    @State private var camera3DToken: Int = 0
    @State private var routeCameraCoords: [CLLocationCoordinate2D] = []
    @State private var routeCameraBottomPadding: CGFloat = 340
    @State private var routeCameraToken: Int = 0

    // Cinematic 3D Putar Jejak Replay
    @State private var isReplaying: Bool = false
    @State private var isReplayPaused: Bool = false
    @State private var replayStepIndex: Int = 0
    @State private var replaySpeed: Double = 1.0
    @State private var replayTask: Task<Void, Never>?

    private var theme: ThemeEngine { ThemeEngine.shared }
    private var locEngine: SmartLocationEngine { SmartLocationEngine.shared }
    private var keyboard: KeyboardManager { KeyboardManager.shared }
    private var weatherStore: MapWeatherSolarStore { MapWeatherSolarStore.shared }

    private var activeSolarPhase: SolarPhase {
        weatherStore.effectiveSolarPhase(activeProfile: store.activeProfile)
    }

    private var primaryWeather: MapWeatherSnapshot? {
        weatherStore.primaryWeather(activeProfile: store.activeProfile)
    }

    private var activeWeatherKind: MapWeatherKind {
        weatherStore.effectiveWeatherKind(activeProfile: store.activeProfile)
    }

    private var myActiveRoute: RouteSnapshot? {
        locEngine.routesByProfile[store.activeProfile] ?? locEngine.activeRoute
    }

    private var isMyOtwActive: Bool {
        locEngine.activeDestinationCoord != nil
            || locEngine.activeDestinationLabel != nil
            || myActiveRoute != nil
            || (store.liveLocations[store.activeProfile]?.hasActiveDestination == true)
    }

    private var isRouteFocusMode: Bool {
        goModeTarget != nil || isMyOtwActive || selectedHistoryTrip != nil
    }

    /// Combines real-time GPS breadcrumb trails for both my active OTW and partner's active OTW!
    private var activeOtwTrailsByProfile: [CoupleProfile: [CLLocationCoordinate2D]] {
        var result: [CoupleProfile: [CLLocationCoordinate2D]] = [:]
        if locEngine.activeDestinationCoord != nil, locEngine.activeTripPoints.count >= 2 {
            result[store.activeProfile] = locEngine.activeTripPoints.map {
                CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng)
            }
        } else if let myTrip = store.activeOtwTrip(for: store.activeProfile), myTrip.routePoints.count >= 2 {
            result[store.activeProfile] = myTrip.routePoints.map {
                CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng)
            }
        }

        let partner = store.activeProfile.partner
        if let partnerTrip = store.activeOtwTrip(for: partner), partnerTrip.routePoints.count >= 2 {
            var coords = partnerTrip.routePoints.map {
                CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng)
            }
            if let liveP = store.liveLocations[partner], !liveP.ghostMode {
                coords.append(CLLocationCoordinate2D(latitude: liveP.lat, longitude: liveP.lng))
            }
            result[partner] = coords
        }
        return result
    }

    private var activePreviewRoutes: [RouteSnapshot] {
        guard goModeTarget != nil else { return [] }
        return goModeBundle?.routesByMode[selectedTravelMode] ?? []
    }

    private var currentActiveDestinationCoord: CLLocationCoordinate2D? {
        if let c = goModeTarget?.coordinate { return c }
        if let c = locEngine.activeDestinationCoord { return c }
        if let c = myActiveRoute?.destinationCoordinate { return c }
        if let rec = store.liveLocations[store.activeProfile], rec.hasActiveDestination,
           let lat = rec.destinationLat, let lng = rec.destinationLng {
            return CLLocationCoordinate2D(latitude: lat, longitude: lng)
        }
        return nil
    }

    private var currentActiveDestinationLabel: String? {
        goModeTarget?.label
            ?? locEngine.activeDestinationLabel
            ?? myActiveRoute?.destinationLabel
            ?? store.liveLocations[store.activeProfile]?.destinationLabel
    }

    private var currentActiveDestinationIsPartner: Bool {
        if let t = goModeTarget { return t.isPartner }
        if let lbl = currentActiveDestinationLabel {
            return lbl.lowercased() == store.partnerDisplayName.lowercased()
                || lbl.lowercased() == store.activeProfile.partner.rawValue.lowercased()
        }
        return false
    }

    private var chronologicalPins: [MemoryPin] {
        store.visiblePins.sorted { $0.date < $1.date }
    }

    private var replayCompletedCoords: [CLLocationCoordinate2D] {
        guard isReplaying, !chronologicalPins.isEmpty else { return [] }
        let upper = min(replayStepIndex, chronologicalPins.count - 1)
        return chronologicalPins[0...upper].map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
    }

    private var replayRemainingCoords: [CLLocationCoordinate2D] {
        guard isReplaying, chronologicalPins.count >= 2 else { return [] }
        let start = min(replayStepIndex, chronologicalPins.count - 1)
        return chronologicalPins[start..<chronologicalPins.count].map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
    }

    private var currentMoods: [CoupleProfile: MoodExpression] {
        [
            .savero: store.latestMood(for: .savero),
            .soffie: store.latestMood(for: .soffie)
        ]
    }

    /// Keeps selectedPin in sync whenever the user edits a MemoryPin!
    private var resolvedSelectedPin: MemoryPin? {
        guard let sp = selectedPin else { return nil }
        return store.pins.first(where: { $0.id == sp.id }) ?? sp
    }

    var body: some View {
        let _ = theme.palette
        GeometryReader { geo in
            ZStack {
                // 1. Full-Bleed Native 3D MapKit Canvas
                ZenlyInteractiveMapView(
                    layerMode: layerMode,
                    mapStyleIndex: mapStyleIndex,
                    is3DMode: is3DMode,
                    solarPhase: activeSolarPhase,
                    fogDisplayMode: fogDisplayMode,
                    isRouteFocusMode: isRouteFocusMode,
                    isTimelineActive: isTimelineActive,
                    fogCells: store.visitedFogCells,
                    liveLocations: store.liveLocations,
                    weatherByProfile: weatherStore.weatherByProfile,
                    activeProfile: store.activeProfile,
                    partnerDisplayName: store.partnerDisplayName,
                    moods: currentMoods,
                    isTogetherNow: locEngine.isTogetherNow,
                    togetherMinutes: locEngine.togetherMinutes,
                    togetherMidpoint: locEngine.togetherMidpoint,
                    isMeetingConfirmedToday: store.isMyMeetingLockedToday || store.isMutualMeetingToday,
                    routesByProfile: locEngine.routesByProfile,
                    activeOtwTrailsByProfile: activeOtwTrailsByProfile,
                    selectedHistoryTrip: selectedHistoryTrip,
                    previewRoutes: activePreviewRoutes,
                    selectedPreviewRouteIndex: selectedRouteIndex,
                    routeDestinationCoord: currentActiveDestinationCoord,
                    routeDestinationLabel: currentActiveDestinationLabel,
                    routeDestinationIsPartner: currentActiveDestinationIsPartner,
                    memoryPins: store.visiblePins,
                    resolvedPhotoURLs: store.resolvedPinPhotoURLs,
                    selectedPinId: resolvedSelectedPin?.id,
                    landmarks: store.knownPlaces,
                    selectedLandmarkId: selectedLandmark?.id,
                    selectedProfile: selectedProfile,
                    droppedOrSelectedPlace: selectedPlace,
                    replayCompletedCoords: replayCompletedCoords,
                    replayRemainingCoords: replayRemainingCoords,
                    cameraTargetRegion: cameraTargetRegion,
                    cameraCommandToken: cameraCommandToken,
                    camera3DCommand: camera3DCommand,
                    routeCameraCoords: routeCameraCoords,
                    routeCameraBottomPadding: routeCameraBottomPadding,
                    routeCameraToken: routeCameraToken,
                    onSelectMemoryPin: { pin in selectMemoryPin(pin) },
                    onSelectLandmark: { place in selectLandmark(place) },
                    onSelectLivePerson: { profile in selectLivePerson(profile) },
                    onSelectPreviewRouteIndex: { idx in
                        withAnimation(.easeOut(duration: 0.18)) {
                            selectedRouteIndex = idx
                        }
                        frameActiveGoModeRoute()
                    },
                    onSelectNativePOI: { name, coord in handleNativePOITap(name: name, coordinate: coord) },
                    onLongPressCoordinate: { coord in handleLongPressDropPin(coordinate: coord) },
                    onTapEmptyMap: { clearAllSelections() }
                )
                .ignoresSafeArea()

                // 2. Hardware GPU CAEmitterLayer Weather & Solar Atmosphere Overlay (0% SwiftUI Tick Overhead!)
                MapAtmosphereOverlayView(
                    solarPhase: activeSolarPhase,
                    weatherKind: activeWeatherKind,
                    isWeatherEffectsEnabled: weatherStore.isWeatherEffectsEnabled,
                    isTimelineActive: isTimelineActive
                )

                // 3. Minimalist Top Header + Right Control Rail + Draggable Bottom Sheet (Zero Search Clutter!)
                VStack(spacing: 0) {
                    topFloatingBar

                    if goModeTarget == nil {
                        HStack {
                            Spacer()
                            rightVerticalControlRail
                        }
                        .padding(.top, 10)
                        .transition(.opacity)
                    }

                    Spacer(minLength: 0)

                    bottomFloatingSection(availableHeight: geo.size.height)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, (keyboard.isKeyboardVisible || isProfileReplyFocused) ? 10 : (MusicPlayerEngine.shared.hasActiveTrack ? 148 : 84))
            }
        }
        .onAppear {
            locEngine.requestPermissionAndStart()
            syncExternalMapModeIfNeeded()
            consumePendingWishlistPlaceIfNeeded()
            if !hasFittedInitialCamera && store.pendingMapWishlistPlace == nil {
                hasFittedInitialCamera = true
                fitMapToCouple()
            }
            // Stagger network fetches slightly so opening the Map tab renders at instant 60fps!
            Task {
                try? await Task.sleep(for: .milliseconds(180))
                weatherStore.refreshIfNeeded(liveLocations: store.liveLocations)
                await store.locationMap.refreshOtwTrips()
                await locEngine.syncRoutesFromLiveLocations(store.liveLocations)
            }
        }
        .onChange(of: store.pendingMapWishlistPlace?.id) { _, _ in
            consumePendingWishlistPlaceIfNeeded()
        }
        .onChange(of: store.mapModeIndex) { _, _ in
            syncExternalMapModeIfNeeded()
        }
        .onChange(of: coupleLocationFingerprint) { _, _ in
            weatherStore.refreshIfNeeded(liveLocations: store.liveLocations)
            Task {
                await locEngine.syncRoutesFromLiveLocations(store.liveLocations)
            }
        }
        .onChange(of: selectedTravelMode) { _, _ in
            frameActiveGoModeRoute()
        }
        .onChange(of: showJourneySteps) { _, _ in
            frameActiveGoModeRoute()
        }
        .onDisappear {
            stopReplay()
            goRouteTask?.cancel()
        }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .addLandmark(let prefill):
                    AddLandmarkSheetView(
                        initialTitle: prefill?.name,
                        initialAddress: prefill?.subtitle,
                        initialCoordinate: prefill?.coordinate
                    )
                    .environment(store)
                case .addMemoryPin(let prefill):
                    AddMemoryPinSheetView(
                        initialTitle: prefill?.name,
                        initialAddress: prefill?.subtitle,
                        initialCoordinate: prefill?.coordinate
                    )
                    .environment(store)
                case .editMemoryPin(let pin):
                    AddMemoryPinSheetView(existingPin: pin)
                        .environment(store)
                case .memoryDetail(let pin):
                    MemoryPinDetailModal(pin: pin)
                        .environment(store)
                case .findNearby(let target):
                    FindNearbyRadarSheet(
                        targetProfile: target,
                        onOpenOtw: {
                            selectedProfile = nil
                            openGoModeToPartner()
                        }
                    )
                    .environment(store)
                case .layers:
                    MapLayerPickerSheet(
                        mapStyleIndex: $mapStyleIndex,
                        is3DMode: $is3DMode,
                        fogDisplayMode: $fogDisplayMode,
                        layerMode: $layerMode,
                        onRefreshWeather: {
                            weatherStore.refreshIfNeeded(liveLocations: store.liveLocations, force: true)
                        }
                    )
                    .environment(store)
                }
            }
            .applyAppTheme()
        }
    }

    // MARK: - 1. Ultra-Clean Minimalist Top Bar (Quiet Status Pill + Live Weather Chip + Quick "+")

    @ViewBuilder
    private var topFloatingBar: some View {
        if let target = goModeTarget {
            HStack(spacing: 8) {
                Button {
                    Haptics.tap()
                    closeGoMode()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36)
                        .liquidGlassPill(interactive: true)
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.94))

                HStack(spacing: 8) {
                    Circle()
                        .fill((goModeBundle?.usedGoogleRoutes ?? false) ? SemanticPalette.trafficSmooth : theme.accent)
                        .frame(width: 6, height: 6)
                    Text("\(AppStrings.t("Ke", en: "To")) \(target.label)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .liquidGlassPill(interactive: false)

                Spacer(minLength: 4)

                Button {
                    Haptics.tap()
                    frameActiveGoModeRoute()
                } label: {
                    Image(systemName: "scope")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .frame(width: 36, height: 36)
                        .liquidGlassPill(interactive: true)
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.94))
            }
            .transition(.opacity)
        } else {
            AdaptiveChromeGroup(spacing: 8) {
                HStack(spacing: 8) {
                    // Unified High-Contrast Map Status Pill
                    HStack(spacing: 6) {
                        if let partnerTrip = store.activeOtwTrip(for: store.activeProfile.partner) {
                            Circle().fill(SemanticPalette.trafficSmooth).frame(width: 7, height: 7)
                            Text("\(store.partnerDisplayName) OTW · \(partnerTrip.formattedDuration)")
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                        } else if isMyOtwActive, let el = locEngine.activeOtwElapsedMinutes {
                            Circle().fill(theme.accent).frame(width: 7, height: 7)
                            Text(AppStrings.t("OTW · \(el) mnt", en: "OTW · \(el) min"))
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                        } else {
                            Text(AppStrings.tabMap)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.ink)
                            if fogDisplayMode != .clean {
                                Text("· \(store.visitedFogCells.count)")
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .foregroundStyle(theme.secondaryInk)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .adaptiveAppChrome(shape: .capsule, interactive: false, emphasis: .highContrast)

                    Spacer(minLength: 4)

                    // Live Weather & Solar Chip (Tap -> Layers & Atmosphere Sheet)
                    Button {
                        Haptics.tap()
                        activeSheet = .layers
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: activeWeatherKind.symbolName(isNight: activeSolarPhase == .night))
                                .font(.footnote.weight(.medium))
                                .symbolRenderingMode(.multicolor)
                            Text(primaryWeather?.roundedTempText ?? activeSolarPhase.title)
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .adaptiveAppChrome(shape: .capsule, interactive: true, emphasis: .highContrast)
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))
                    .accessibilityLabel(AppStrings.t("Cuaca & Lapisan Peta", en: "Weather & Map Layers"))

                    // Quick "+" Menu (Add Memory Pin / Save 3D Landmark)
                    Menu {
                        Button {
                            Haptics.tap()
                            activeSheet = .addMemoryPin(nil)
                        } label: {
                            Label(AppStrings.t("Tambah Pin Kenangan", en: "Add Memory Pin"), systemImage: "photo.badge.plus")
                        }

                        Button {
                            Haptics.tap()
                            activeSheet = .addLandmark(nil)
                        } label: {
                            Label(AppStrings.t("Simpan Landmark 3D", en: "Save 3D Landmark"), systemImage: "building.2.crop.circle")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.accentInk)
                            .frame(width: 40, height: 40)
                            .background(theme.accent, in: Circle())
                            .shadow(color: Color.black.opacity(0.18), radius: 6, y: 2)
                    }
                    .accessibilityLabel(AppStrings.t("Tambah di Peta", en: "Add to Map"))
                }
            }
        }
    }

    // MARK: - 2. Unified Apple Maps Vertical Control Rail (Single Cohesive High-Contrast Capsule)

    private var rightVerticalControlRail: some View {
        VStack(spacing: 0) {
            Button {
                Haptics.selection()
                withAnimation(.easeOut(duration: 0.2)) {
                    is3DMode.toggle()
                }
            } label: {
                Text(is3DMode ? "3D" : "2D")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(is3DMode ? theme.accent : theme.ink)
                    .frame(width: 42, height: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(is3DMode ? "3D" : "2D")

            Rectangle()
                .fill(theme.separator.opacity(0.65))
                .frame(width: 24, height: 0.5)

            Button {
                Haptics.tap()
                activeSheet = .layers
            } label: {
                Image(systemName: fogDisplayMode == .clean ? "square.3.layers.3d" : fogDisplayMode.systemImage)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(fogDisplayMode == .clean ? theme.ink : theme.accent)
                    .frame(width: 42, height: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppStrings.t("Lapisan Peta", en: "Map Layers"))

            Rectangle()
                .fill(theme.separator.opacity(0.65))
                .frame(width: 24, height: 0.5)

            Button {
                Haptics.selection()
                locEngine.toggleGhostMode()
            } label: {
                Image(systemName: locEngine.isGhostMode ? "eye.slash.fill" : "location.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(locEngine.isGhostMode ? SemanticPalette.destructive : theme.ink)
                    .frame(width: 42, height: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppStrings.ghostMode)

            Rectangle()
                .fill(theme.separator.opacity(0.65))
                .frame(width: 24, height: 0.5)

            Button {
                Haptics.tap()
                fitMapToCouple()
            } label: {
                Image(systemName: "scope")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.ink)
                    .frame(width: 42, height: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppStrings.t("Pusatkan Peta", en: "Recenter Map"))
        }
        .adaptiveAppChrome(shape: .roundedRect(14), interactive: true, emphasis: .highContrast)
    }

    // MARK: - 3. Bottom Floating Section

    @ViewBuilder
    private func bottomFloatingSection(availableHeight: CGFloat) -> some View {
        if let target = goModeTarget {
            ZenlyGoModeSheetView(
                target: target,
                bundle: goModeBundle,
                isLoading: isLoadingGoRoutes,
                selectedMode: $selectedTravelMode,
                selectedRouteIndex: $selectedRouteIndex,
                showJourneySteps: $showJourneySteps,
                isAlreadyActiveOtw: isMyOtwActive && (currentActiveDestinationLabel?.lowercased() == target.label.lowercased()),
                partnerDisplayName: store.partnerDisplayName,
                onStartOtw: { route in
                    locEngine.setActiveOtwRoute(route)
                    withAnimation(.easeOut(duration: 0.22)) {
                        goModeTarget = nil
                        showJourneySteps = false
                    }
                    frameCoordinatesOnMap(route.polylineCoordinates, bottomPadding: 210)
                    store.showBanner("OTW \(route.destinationLabel) · \(SmartLocationEngine.formatDurationMinutes(route.etaMinutes))")
                    Task {
                        try? await Task.sleep(for: .milliseconds(600))
                        await store.locationMap.refreshOtwTrips()
                    }
                },
                onStopOtw: { stopActiveOtw() },
                onSelectRouteIndex: { idx in
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedRouteIndex = idx
                    }
                    frameActiveGoModeRoute()
                }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if isReplaying, chronologicalPins.indices.contains(replayStepIndex) {
            let current = chronologicalPins[replayStepIndex]
            MapReplayControlsView(
                currentPin: current,
                currentIndex: replayStepIndex,
                totalCount: chronologicalPins.count,
                photoURL: current.photos.first.flatMap { store.resolvedPhotoURL(for: $0) },
                isPaused: isReplayPaused,
                speedMultiplier: replaySpeed,
                onPrev: { stepReplay(by: -1) },
                onTogglePlayPause: { toggleReplayPause() },
                onNext: { stepReplay(by: 1) },
                onToggleSpeed: {
                    replaySpeed = replaySpeed > 1.5 ? 1.0 : 2.0
                    if !isReplayPaused { scheduleReplayLoop() }
                },
                onOpenDetail: { activeSheet = .memoryDetail(current) },
                onStop: { stopReplay() }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            MapDraggableSheetView(
                detent: $sheetDetent,
                exploreTab: $exploreTab,
                availableHeight: availableHeight,
                selectedProfile: selectedProfile,
                selectedPin: resolvedSelectedPin,
                selectedLandmark: selectedLandmark,
                selectedPlace: selectedPlace,
                selectedHistoryTrip: selectedHistoryTrip,
                isMyOtwActive: isMyOtwActive,
                myActiveRoute: myActiveRoute,
                activeDestinationLabel: currentActiveDestinationLabel,
                activeDestinationCoord: currentActiveDestinationCoord,
                activeDestinationIsPartner: currentActiveDestinationIsPartner,
                onTapAvatarFly: { profile in selectLivePerson(profile) },
                onClearSelectedPlace: {
                    withAnimation(.easeOut(duration: 0.18)) { selectedPlace = nil }
                },
                onOpenOtwToPlace: { item in
                    selectedPlace = nil
                    openGoMode(label: item.name, coordinate: item.coordinate, isPartner: false, fallbackAddress: item.subtitle)
                },
                onSavePlaceAsLandmark: { item in activeSheet = .addLandmark(item) },
                onSavePlaceAsMemory: { item in activeSheet = .addMemoryPin(item) },
                onOpenGoogleMaps: { coord, name in openInGoogleMaps(coordinate: coord, label: name) },
                onOpenOtwToPartner: { openGoModeToPartner() },
                onTapActiveOtwCard: {
                    if let coord = currentActiveDestinationCoord {
                        openGoMode(
                            label: currentActiveDestinationLabel ?? store.partnerDisplayName,
                            coordinate: coord,
                            isPartner: currentActiveDestinationIsPartner,
                            fallbackAddress: myActiveRoute?.summary
                        )
                    }
                },
                onStopActiveOtw: { stopActiveOtw() },
                onFrameActiveRoute: {
                    if let route = myActiveRoute, route.polylineCoordinates.count >= 2 {
                        frameCoordinatesOnMap(route.polylineCoordinates, bottomPadding: 210)
                    } else {
                        fitMapToCouple()
                    }
                },
                onStartReplay: { startReplay() },
                onTapExploreLandmark: { place in
                    sheetDetent = .compact
                    selectLandmark(place)
                },
                onTapExploreMemory: { pin in
                    sheetDetent = .compact
                    selectMemoryPin(pin)
                },
                onSelectHistoryTrip: { trip in
                    selectHistoryTrip(trip)
                },
                onClearHistoryTrip: {
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedHistoryTrip = nil
                    }
                    fitMapToCouple()
                },
                onFrameHistoryTrip: { trip in
                    frameHistoryTrip(trip)
                },
                onDeleteHistoryTrip: { trip in
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedHistoryTrip = nil
                    }
                    Task { await store.deleteOtwTrip(trip) }
                    fitMapToCouple()
                },
                onAddLandmark: { activeSheet = .addLandmark(nil) },
                onAddMemoryPin: { activeSheet = .addMemoryPin(nil) },
                distanceTextFor: { lat, lng in distanceFromMeText(lat: lat, lng: lng) },
                personPeekContent: { profile in liveProfilePeekCard(profile) },
                memoryPeekContent: { pin in memoryPinPeekCard(pin) },
                landmarkPeekContent: { place in landmarkPeekCard(place) }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: - 4. Contextual Peek Cards (Person + Live OTW Trail · Editable Memory Pin · 3D Landmark)

    private func liveProfilePeekCard(_ profile: CoupleProfile) -> some View {
        let isPartner = profile != store.activeProfile
        let displayName = store.displayName(for: profile)
        let rec = store.liveLocations[profile]
        let areaLabel = store.resolvedLocationLabel(for: profile)
        let distText = isPartner ? rec.flatMap { distanceFromMeText(lat: $0.lat, lng: $0.lng) } : nil
        let freshness = relativeLocationFreshness(rec?.updatedAt)
        let isMoving = (rec?.speedMps ?? 0) > 2.5
        let speedKmh = Int(round((rec?.speedMps ?? 0) * 3.6))
        let note = store.coupleNotes[profile]
        let wSnap = weatherStore.weather(for: profile)
        let activeTrip = store.activeOtwTrip(for: profile)

        return VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                AnimatedChibiView(
                    profile: profile,
                    mood: store.latestMood(for: profile),
                    size: 48,
                    interactive: false
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(displayName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)

                        if let wSnap {
                            HStack(spacing: 3) {
                                Image(systemName: wSnap.symbolName)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .symbolRenderingMode(.multicolor)
                                Text(wSnap.roundedTempText)
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(theme.ink)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.surface2, in: Capsule())
                        }

                        if let rec {
                            let lowBat = rec.batteryPct <= 20 && !rec.isCharging
                            HStack(spacing: 2) {
                                if rec.isCharging {
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(SemanticPalette.trafficSmooth)
                                }
                                Text("\(rec.batteryPct)%")
                                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(lowBat ? SemanticPalette.batteryCritical : theme.secondaryInk)
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        Circle()
                            .fill(freshness.isLive ? SemanticPalette.trafficSmooth : theme.secondaryInk.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text(isMoving ? "\(areaLabel) · \(speedKmh) km/j" : "\(areaLabel) · \(freshness.label)")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }

                    if let distText {
                        Text("\(distText) \(AppStrings.t("dari kamu", en: "from you"))\(wSnap.map { " · \($0.kind.shortLabel)" } ?? "")")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(theme.ink.opacity(0.82))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    Haptics.tap()
                    withAnimation(.easeOut(duration: 0.20)) {
                        isProfileReplyFocused = false
                        showProfileReplyField = false
                        selectedProfile = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.secondaryInk)
                        .frame(width: 32, height: 32)
                        .background(theme.surface2, in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Live Active OTW Banner for this Person (Shows Elapsed Duration + Route Taken!)
            if let activeTrip {
                Button {
                    Haptics.tap()
                    selectedProfile = nil
                    selectHistoryTrip(activeTrip)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(SemanticPalette.trafficSmooth)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("OTW \(activeTrip.destinationLabel) · \(AppStrings.t("Sudah", en: "Elapsed")) \(activeTrip.formattedDuration)")
                                .font(.system(size: 12, weight: .bold).monospacedDigit())
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                            let dist = activeTrip.distanceMeters > 0
                                ? SmartLocationEngine.formatDistanceKm(Double(activeTrip.distanceMeters))
                                : AppStrings.t("Merekam jalur...", en: "Recording route...")
                            Text("\(dist)\(rec?.etaMinutes.map { " · ETA \($0) mnt lagi" } ?? "")")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(theme.secondaryInk)
                        }
                        Spacer()
                        Text(AppStrings.t("Lihat Rute", en: "Route"))
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(SemanticPalette.trafficSmooth, in: Capsule())
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(SemanticPalette.trafficSmooth.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            if let note, note.hasContent {
                HStack(spacing: 8) {
                    Image(systemName: note.musicTitle != nil ? "music.note" : "quote.bubble")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryInk)
                    Text(note.noteText.isEmpty ? (note.musicTitle ?? "") : note.noteText)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.surface2.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if isPartner,
               let pListen = MusicPlayerEngine.shared.partnerListening,
               let pTrack = pListen.track,
               pListen.isPlaying {
                Button {
                    Haptics.medium()
                    MusicPlayerEngine.shared.joinPartnerListening()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.accent)
                        Text("\(pTrack.title) · \(pTrack.artist)")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(AppStrings.t("Ikut Dengar", en: "Listen"))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.accentInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(theme.accent, in: Capsule())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.97))
            }

            if isPartner,
               let activeWatch = store.locationWatchAlerts.first(where: { $0.isActive && $0.watcherProfile == store.activeProfile.rawValue && $0.targetProfile == profile.rawValue }) {
                HStack(spacing: 8) {
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.accent)
                    Text(activeWatch.isDeparture
                         ? AppStrings.t("Kabari saat berangkat dari \(activeWatch.placeLabel)", en: "Notify when leaving \(activeWatch.placeLabel)")
                         : AppStrings.t("Kabari saat sampai di \(activeWatch.placeLabel)", en: "Notify when arriving at \(activeWatch.placeLabel)"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        Task { await store.removeLocationWatchAlert(activeWatch) }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 22, height: 22)
                            .background(theme.surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.surface2.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if isPartner {
                if showProfileReplyField {
                    HStack(spacing: 8) {
                        Button {
                            Haptics.tap()
                            withAnimation(.easeOut(duration: 0.18)) {
                                isProfileReplyFocused = false
                                showProfileReplyField = false
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.secondaryInk)
                                .frame(width: 36, height: 36)
                                .background(theme.surface2, in: Circle())
                        }
                        .buttonStyle(.plain)

                        TextField(
                            AppStrings.t("Balas \(displayName)...", en: "Reply to \(displayName)..."),
                            text: $profileReplyDraft
                        )
                        .font(.system(size: 14))
                        .foregroundStyle(theme.ink)
                        .focused($isProfileReplyFocused)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(theme.surface2.opacity(0.85), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .submitLabel(.send)
                        .onSubmit { sendProfileMapReply(to: profile, areaLabel: areaLabel) }

                        let canSend = !profileReplyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSendingProfileReply
                        Button {
                            sendProfileMapReply(to: profile, areaLabel: areaLabel)
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.accentInk)
                                .frame(width: 36, height: 36)
                                .background(theme.accent, in: Circle())
                                .opacity(canSend ? 1.0 : 0.38)
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.97))
                        .disabled(!canSend)
                    }
                } else {
                    HStack(spacing: 8) {
                        Button {
                            Haptics.tap()
                            selectedProfile = nil
                            openGoModeToPartner()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "scooter")
                                    .font(.system(size: 14, weight: .medium))
                                Text("OTW")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(theme.accentInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.97))

                        Button {
                            Haptics.tap()
                            withAnimation(.easeOut(duration: 0.18)) {
                                showProfileReplyField = true
                            }
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(80))
                                isProfileReplyFocused = true
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "bubble.left")
                                    .font(.system(size: 14, weight: .medium))
                                Text(AppStrings.t("Balas", en: "Reply"))
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundStyle(theme.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.97))

                        Button {
                            Haptics.tap()
                            activeSheet = .findNearby(profile)
                        } label: {
                            Image(systemName: "safari")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .frame(width: 40, height: 40)
                                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.97))

                        Menu {
                            if let rec {
                                Button {
                                    Task {
                                        await store.addLocationWatchAlert(
                                            isDeparture: true,
                                            placeLabel: areaLabel,
                                            lat: rec.lat,
                                            lng: rec.lng
                                        )
                                    }
                                } label: {
                                    Label(AppStrings.t("Berangkat dari \(areaLabel)", en: "Leaves \(areaLabel)"), systemImage: "figure.walk.departure")
                                }
                            }
                            if !store.knownPlaces.isEmpty {
                                Section(AppStrings.t("Kabari saat sampai di", en: "Notify when arriving at")) {
                                    ForEach(store.knownPlaces.prefix(6)) { place in
                                        Button {
                                            Task {
                                                await store.addLocationWatchAlert(
                                                    isDeparture: false,
                                                    placeLabel: place.label,
                                                    lat: place.lat,
                                                    lng: place.lng
                                                )
                                            }
                                        } label: {
                                            Label(place.label, systemImage: place.resolvedIconName)
                                        }
                                    }
                                }
                            }
                        } label: {
                            let hasWatch = store.locationWatchAlerts.contains { $0.isActive && $0.watcherProfile == store.activeProfile.rawValue && $0.targetProfile == profile.rawValue }
                            Image(systemName: hasWatch ? "bell.badge.fill" : "bell")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(hasWatch ? theme.accent : theme.ink)
                                .frame(width: 40, height: 40)
                                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        Button {
                            Haptics.tap()
                            selectedProfile = nil
                            Task { await store.startOutgoingCall(peer: .partner, isVideo: false) }
                        } label: {
                            Image(systemName: "phone.fill")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.ink)
                                .frame(width: 40, height: 40)
                                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(GelatinousPressStyle(scale: 0.97))
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Button {
                        Haptics.tap()
                        selectedProfile = nil
                        activeSheet = .addLandmark(nil)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "building.2.crop.circle")
                                .font(.system(size: 14, weight: .medium))
                            Text(AppStrings.t("Simpan Landmark 3D", en: "Save 3D Landmark"))
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(theme.surface2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.97))

                    Button {
                        Haptics.selection()
                        locEngine.toggleGhostMode()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: locEngine.isGhostMode ? "eye.slash" : "location")
                                .font(.system(size: 14, weight: .medium))
                            Text(locEngine.isGhostMode ? AppStrings.t("Mode Hantu", en: "Ghost On") : "Live")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(locEngine.isGhostMode ? .white : theme.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(
                            locEngine.isGhostMode ? SemanticPalette.destructive : theme.surface2,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.97))
                }
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 24)
        .keyboardProtectedZone("map-profile-reply")
    }

    private func memoryPinPeekCard(_ pin: MemoryPin) -> some View {
        let firstURL = pin.photos.first.flatMap { store.resolvedPhotoURL(for: $0) }
        let distText = distanceFromMeText(lat: pin.lat, lng: pin.lng)

        return HStack(spacing: 12) {
            ZStack {
                if let url = firstURL {
                    CachedRemoteImage(url: url, maxPixelSize: 180) { img in
                        img.resizable().scaledToFill()
                    } placeholder: {
                        theme.surface2
                    }
                } else {
                    pin.category.tintColor.opacity(0.22)
                    Image(systemName: pin.category.systemImage)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(pin.category.tintColor)
                }
            }
            .frame(width: 64, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(theme.separator, lineWidth: 0.8)
            )
            .onTapGesture {
                Haptics.tap()
                activeSheet = .memoryDetail(pin)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(pin.title)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Button {
                        withAnimation(GraviMotion.ui) { selectedPin = nil }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 24, height: 24)
                            .background(theme.surface2, in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Text("\(JakartaDate.formatDisplay(pin.date))\(pin.time.map { " · \($0)" } ?? "")\(distText.map { " · \($0)" } ?? "")")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)

                HStack(spacing: 7) {
                    Button {
                        Haptics.tap()
                        openGoMode(
                            label: pin.title,
                            coordinate: CLLocationCoordinate2D(latitude: pin.lat, longitude: pin.lng),
                            isPartner: false,
                            fallbackAddress: pin.category.label
                        )
                    } label: {
                        Label("OTW", systemImage: "scooter")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.accentInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(theme.accent, in: Capsule())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))

                    Button {
                        Haptics.tap()
                        activeSheet = .editMemoryPin(pin)
                    } label: {
                        Label(AppStrings.t("Edit", en: "Edit"), systemImage: "pencil")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(theme.surface2, in: Capsule())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))

                    Button {
                        Haptics.tap()
                        activeSheet = .memoryDetail(pin)
                    } label: {
                        Text(AppStrings.t("Detail", en: "Details"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(theme.surface2, in: Capsule())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))
                }
                .padding(.top, 2)
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 24)
    }

    private func landmarkPeekCard(_ place: KnownPlace) -> some View {
        let distText = distanceFromMeText(lat: place.lat, lng: place.lng)
        let kind = ZenlyBuildingKind.resolve(for: place)
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(kind.primaryTint.opacity(0.16))
                    .frame(width: 48, height: 48)
                Image(systemName: kind.badgeSymbol)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(kind.primaryTint)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(place.label)
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        withAnimation(GraviMotion.ui) { selectedLandmark = nil }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(theme.secondaryInk)
                            .frame(width: 24, height: 24)
                            .background(theme.surface2, in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Text("\(place.ownerScope)\(distText.map { " · \($0)" } ?? "") · \(place.aliases.prefix(3).joined(separator: ", "))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryInk)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Button {
                        Haptics.tap()
                        openGoMode(
                            label: place.label,
                            coordinate: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lng),
                            isPartner: false,
                            fallbackAddress: place.ownerScope
                        )
                    } label: {
                        Label(AppStrings.t("OTW ke Sini", en: "OTW Here"), systemImage: "scooter")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.accentInk)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5.5)
                            .background(theme.accent, in: Capsule())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.94))

                    Button {
                        Haptics.tap()
                        openInGoogleMaps(coordinate: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lng), label: place.label)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5.5)
                            .background(theme.surface2, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button(role: .destructive) {
                        let target = place
                        withAnimation(GraviMotion.ui) { selectedLandmark = nil }
                        Task { await store.deleteKnownPlace(target) }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(SemanticPalette.destructive)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5.5)
                            .background(SemanticPalette.destructive.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
        }
        .padding(12)
        .liquidGlassCard(cornerRadius: 24)
    }

    // MARK: - 5. Selection, POI Tap, Long-Press Drop Pin & Trip History Actions

    private func selectMemoryPin(_ pin: MemoryPin) {
        withAnimation(.easeOut(duration: 0.20)) {
            selectedLandmark = nil
            selectedProfile = nil
            selectedPlace = nil
            selectedHistoryTrip = nil
            showProfileReplyField = false
            isProfileReplyFocused = false
            selectedPin = pin
        }
        fly3DCamera(to: CLLocationCoordinate2D(latitude: pin.lat, longitude: pin.lng), distance: 1250, pitch: 48)
    }

    private func selectLandmark(_ place: KnownPlace) {
        withAnimation(.easeOut(duration: 0.20)) {
            selectedPin = nil
            selectedProfile = nil
            selectedPlace = nil
            selectedHistoryTrip = nil
            showProfileReplyField = false
            isProfileReplyFocused = false
            selectedLandmark = place
        }
        fly3DCamera(to: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lng), distance: 1100, pitch: 50)
    }

    private func selectLivePerson(_ profile: CoupleProfile) {
        withAnimation(.easeOut(duration: 0.22)) {
            selectedPin = nil
            selectedLandmark = nil
            selectedPlace = nil
            selectedHistoryTrip = nil
            selectedProfile = profile
            showProfileReplyField = false
            profileReplyDraft = ""
            isProfileReplyFocused = false
        }
        if let rec = store.liveLocations[profile] {
            fly3DCamera(to: CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng), distance: 950, pitch: 48)
        }
    }

    private func selectHistoryTrip(_ trip: OtwTripRecord) {
        withAnimation(.easeOut(duration: 0.20)) {
            selectedPin = nil
            selectedLandmark = nil
            selectedProfile = nil
            selectedPlace = nil
            sheetDetent = .compact
            selectedHistoryTrip = trip
        }
        frameHistoryTrip(trip)
    }

    private func frameHistoryTrip(_ trip: OtwTripRecord) {
        var coords = trip.routePoints.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
        if coords.count < 2 {
            coords = [
                CLLocationCoordinate2D(latitude: trip.originLat, longitude: trip.originLng),
                CLLocationCoordinate2D(latitude: trip.destinationLat, longitude: trip.destinationLng)
            ]
        }
        frameCoordinatesOnMap(coords, bottomPadding: 280)
    }

    private func handleNativePOITap(name: String, coordinate: CLLocationCoordinate2D) {
        let initial = MapPlaceResult(
            id: "poi-\(String(format: "%.5f,%.5f", coordinate.latitude, coordinate.longitude))",
            name: name,
            subtitle: AppStrings.t("Memuat alamat...", en: "Loading address..."),
            lat: coordinate.latitude,
            lng: coordinate.longitude,
            categoryHint: nil,
            source: .applePOI,
            rating: nil,
            userRatingCount: nil,
            isOpenNow: nil,
            googleMapsURL: nil
        )
        withAnimation(.easeOut(duration: 0.20)) {
            selectedPin = nil
            selectedLandmark = nil
            selectedProfile = nil
            selectedHistoryTrip = nil
            selectedPlace = initial
        }
        fly3DCamera(to: coordinate, distance: 1050, pitch: 50)
        Task {
            let resolved = await MapPlaceSearchService.shared.reverseGeocode(coordinate: coordinate)
            if selectedPlace?.id == initial.id {
                selectedPlace = MapPlaceResult(
                    id: initial.id,
                    name: name,
                    subtitle: resolved.subtitle,
                    lat: coordinate.latitude,
                    lng: coordinate.longitude,
                    categoryHint: nil,
                    source: .applePOI,
                    rating: nil,
                    userRatingCount: nil,
                    isOpenNow: nil,
                    googleMapsURL: nil
                )
            }
        }
    }

    private func handleLongPressDropPin(coordinate: CLLocationCoordinate2D) {
        let pending = MapPlaceResult(
            id: "drop-\(String(format: "%.5f,%.5f", coordinate.latitude, coordinate.longitude))",
            name: AppStrings.t("Pin Pilihan", en: "Dropped Pin"),
            subtitle: AppStrings.t("Mencari alamat...", en: "Looking up address..."),
            lat: coordinate.latitude,
            lng: coordinate.longitude,
            categoryHint: nil,
            source: .droppedPin,
            rating: nil,
            userRatingCount: nil,
            isOpenNow: nil,
            googleMapsURL: nil
        )
        withAnimation(.easeOut(duration: 0.20)) {
            selectedPin = nil
            selectedLandmark = nil
            selectedProfile = nil
            selectedHistoryTrip = nil
            selectedPlace = pending
        }
        fly3DCamera(to: coordinate, distance: 1050, pitch: 50)
        Task {
            let resolved = await MapPlaceSearchService.shared.reverseGeocode(coordinate: coordinate)
            if selectedPlace?.id == pending.id {
                selectedPlace = resolved
            }
        }
    }

    private func clearAllSelections() {
        if selectedPin != nil || selectedLandmark != nil || selectedProfile != nil || selectedPlace != nil || selectedHistoryTrip != nil {
            withAnimation(.easeOut(duration: 0.20)) {
                selectedPin = nil
                selectedLandmark = nil
                selectedProfile = nil
                selectedPlace = nil
                selectedHistoryTrip = nil
                showProfileReplyField = false
                isProfileReplyFocused = false
            }
        } else if sheetDetent != .compact {
            withAnimation(GraviMotion.drag) {
                sheetDetent = .compact
            }
        }
    }

    // MARK: - 6. Camera, Go Mode & Helpers

    private var coupleLocationFingerprint: String {
        let s = store.liveLocations[.savero]
        let f = store.liveLocations[.soffie]
        return "\(s?.lat ?? 0),\(s?.lng ?? 0),\(s?.destinationLabel ?? "")|\(f?.lat ?? 0),\(f?.lng ?? 0),\(f?.destinationLabel ?? "")"
    }

    private func syncExternalMapModeIfNeeded() {
        if store.mapModeIndex == 1 && layerMode != .memories {
            layerMode = .memories
        }
    }

    private func consumePendingWishlistPlaceIfNeeded() {
        guard let wish = store.pendingMapWishlistPlace else { return }
        store.pendingMapWishlistPlace = nil
        hasFittedInitialCamera = true

        // 1. Fast match against saved 3D Landmarks
        if let landmark = store.knownPlaces.first(where: {
            $0.label.localizedCaseInsensitiveContains(wish.name) || wish.name.localizedCaseInsensitiveContains($0.label)
        }) {
            selectLandmark(landmark)
            return
        }

        // 2. Live locate via Apple MapKit + OSM Photon centered near Semarang
        let query = wish.area.isEmpty ? "\(wish.name) Semarang" : "\(wish.name) \(wish.area)"
        let center = myOriginCoordinate()
        store.showBanner(AppStrings.t("Mencari \(wish.name) di peta...", en: "Locating \(wish.name) on map..."))
        Task {
            let results = await MapPlaceSearchService.shared.search(query: query, near: center, limit: 3)
            if let best = results.first {
                withAnimation(.easeOut(duration: 0.22)) {
                    selectedPin = nil
                    selectedLandmark = nil
                    selectedProfile = nil
                    selectedHistoryTrip = nil
                    selectedPlace = best
                }
                fly3DCamera(to: best.coordinate, distance: 1050, pitch: 50)
                Haptics.success()
            } else {
                store.showBanner(AppStrings.t("Lokasi \(wish.name) belum ketemu di peta", en: "Could not locate \(wish.name) on map"))
            }
        }
    }

    private func fly3DCamera(
        to coord: CLLocationCoordinate2D,
        distance: CLLocationDistance = 1200,
        pitch: CGFloat = 48,
        heading: CLLocationDirection = 0
    ) {
        camera3DToken += 1
        camera3DCommand = Map3DCameraCommand(
            lat: coord.latitude,
            lng: coord.longitude,
            distance: distance,
            pitch: pitch,
            heading: heading,
            token: camera3DToken
        )
    }

    private func fitMapToCouple() {
        var coords: [CLLocationCoordinate2D] = []
        for profile in CoupleProfile.allCases {
            if let rec = store.liveLocations[profile], !(rec.ghostMode && profile != store.activeProfile) {
                coords.append(CLLocationCoordinate2D(latitude: rec.lat, longitude: rec.lng))
            }
        }
        if coords.isEmpty, let myLoc = locEngine.currentLocation?.coordinate {
            coords.append(myLoc)
        }
        if coords.isEmpty, let firstPin = store.visiblePins.first {
            coords.append(CLLocationCoordinate2D(latitude: firstPin.lat, longitude: firstPin.lng))
        }
        guard !coords.isEmpty else { return }

        if coords.count == 1 {
            fly3DCamera(to: coords[0], distance: 1600, pitch: 48)
            return
        }
        let lats = coords.map(\.latitude)
        let lngs = coords.map(\.longitude)
        let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0
        let minLng = lngs.min() ?? 0, maxLng = lngs.max() ?? 0
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) * 0.5, longitude: (minLng + maxLng) * 0.5)
        let latDelta = max(0.012, (maxLat - minLat) * 2.25 + 0.005)
        let lngDelta = max(0.012, (maxLng - minLng) * 2.25 + 0.005)
        cameraTargetRegion = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: min(12.0, latDelta), longitudeDelta: min(12.0, lngDelta))
        )
        cameraCommandToken += 1
    }

    private func sendProfileMapReply(to profile: CoupleProfile, areaLabel: String) {
        let text = profileReplyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSendingProfileReply else { return }
        profileReplyDraft = ""
        isSendingProfileReply = true
        isProfileReplyFocused = false
        Task {
            await store.replyToMapProfile(target: profile, locationLabel: areaLabel, replyText: text)
            isSendingProfileReply = false
            withAnimation(.easeOut(duration: 0.20)) {
                showProfileReplyField = false
            }
        }
    }

    private func relativeLocationFreshness(_ isoString: String?) -> (label: String, isLive: Bool) {
        guard let isoString, let date = ChatMessageRecord.parseISO(isoString) else {
            return ("Live", true)
        }
        let secs = max(0, Int(Date().timeIntervalSince(date)))
        if secs < 180 { return ("Live", true) }
        let mins = secs / 60
        if mins < 60 { return (AppStrings.t("\(mins) mnt lalu", en: "\(mins)m ago"), false) }
        let hours = mins / 60
        return (AppStrings.t("\(hours) jam lalu", en: "\(hours)h ago"), false)
    }

    private func myOriginCoordinate() -> CLLocationCoordinate2D {
        locEngine.currentLocation?.coordinate
            ?? store.liveLocations[store.activeProfile].map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
            ?? CLLocationCoordinate2D(latitude: -7.0505, longitude: 110.4381)
    }

    private func openGoModeToPartner() {
        guard let partnerRec = store.liveLocations[store.activeProfile.partner], !partnerRec.ghostMode else {
            store.showBanner(AppStrings.t("Lokasi pasangan sedang terjeda", en: "Partner location is paused"))
            return
        }
        let areaHint = store.resolvedLocationLabel(for: store.activeProfile.partner)
        openGoMode(
            label: store.partnerDisplayName,
            coordinate: CLLocationCoordinate2D(latitude: partnerRec.lat, longitude: partnerRec.lng),
            isPartner: true,
            fallbackAddress: areaHint
        )
    }

    private func openGoMode(
        label: String,
        coordinate: CLLocationCoordinate2D,
        isPartner: Bool,
        fallbackAddress: String?
    ) {
        let origin = myOriginCoordinate()
        let nextTarget = GoModeTarget(
            label: label,
            coordinate: coordinate,
            isPartner: isPartner,
            fallbackAddress: fallbackAddress
        )

        withAnimation(GraviMotion.ui) {
            selectedPin = nil
            selectedLandmark = nil
            selectedProfile = nil
            selectedPlace = nil
            selectedHistoryTrip = nil
            goModeTarget = nextTarget
            goModeBundle = nil
            selectedTravelMode = locEngine.activeTravelMode
            selectedRouteIndex = 0
            showJourneySteps = false
            isLoadingGoRoutes = true
        }

        frameCoordinatesOnMap([origin, coordinate], bottomPadding: 375)

        goRouteTask?.cancel()
        goRouteTask = Task {
            let bundle = await locEngine.fetchMultimodalRoutes(
                from: origin,
                to: coordinate,
                destinationLabel: label,
                fallbackAddress: fallbackAddress
            )
            if Task.isCancelled { return }
            withAnimation(GraviMotion.ui) {
                self.goModeBundle = bundle
                self.isLoadingGoRoutes = false
                self.selectedRouteIndex = 0
                if (bundle.routesByMode[self.selectedTravelMode] ?? []).isEmpty,
                   let firstAvail = OtwTravelMode.allCases.first(where: { !(bundle.routesByMode[$0] ?? []).isEmpty }) {
                    self.selectedTravelMode = firstAvail
                }
            }
            self.frameActiveGoModeRoute()
        }
    }

    private func closeGoMode() {
        goRouteTask?.cancel()
        goRouteTask = nil
        withAnimation(GraviMotion.ui) {
            goModeTarget = nil
            goModeBundle = nil
            showJourneySteps = false
            isLoadingGoRoutes = false
        }
        if locEngine.activeDestinationCoord == nil {
            fitMapToCouple()
        } else if let myRoute = locEngine.routesByProfile[store.activeProfile] ?? locEngine.activeRoute {
            frameCoordinatesOnMap(myRoute.polylineCoordinates, bottomPadding: 210)
        }
    }

    private func stopActiveOtw() {
        goRouteTask?.cancel()
        goRouteTask = nil
        locEngine.clearActiveOtwDestination()
        if var myRec = store.liveLocations[store.activeProfile] {
            myRec.destinationLabel = nil
            myRec.destinationLat = nil
            myRec.destinationLng = nil
            myRec.etaMinutes = nil
            store.liveLocations[store.activeProfile] = myRec
        }
        withAnimation(.easeOut(duration: 0.22)) {
            goModeTarget = nil
            goModeBundle = nil
            showJourneySteps = false
            isLoadingGoRoutes = false
        }
        fitMapToCouple()
        store.showBanner(AppStrings.t("OTW dibatalkan", en: "OTW canceled"))
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            await store.locationMap.refreshOtwTrips()
        }
    }

    private func frameActiveGoModeRoute() {
        let routes = activePreviewRoutes
        let idx = routes.indices.contains(selectedRouteIndex) ? selectedRouteIndex : 0
        let bottomPad: CGFloat = showJourneySteps ? 445 : 375
        if routes.indices.contains(idx), routes[idx].polylineCoordinates.count >= 2 {
            frameCoordinatesOnMap(routes[idx].polylineCoordinates, bottomPadding: bottomPad)
        } else if let target = goModeTarget {
            frameCoordinatesOnMap([myOriginCoordinate(), target.coordinate], bottomPadding: bottomPad)
        }
    }

    private func frameCoordinatesOnMap(_ coords: [CLLocationCoordinate2D], bottomPadding: CGFloat) {
        guard coords.count >= 2 else { return }
        routeCameraCoords = coords
        routeCameraBottomPadding = bottomPadding
        routeCameraToken += 1
    }

    private func distanceFromMeText(lat: Double, lng: Double) -> String? {
        guard let myCoord = locEngine.currentLocation?.coordinate
            ?? store.liveLocations[store.activeProfile].map({ CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }) else {
            return nil
        }
        let d = CLLocation(latitude: myCoord.latitude, longitude: myCoord.longitude)
            .distance(from: CLLocation(latitude: lat, longitude: lng))
        return SmartLocationEngine.formatDistanceKm(d)
    }

    private func openInGoogleMaps(coordinate: CLLocationCoordinate2D, label: String) {
        let lat = coordinate.latitude
        let lng = coordinate.longitude
        if let appURL = URL(string: "comgooglemaps://?q=\(lat),\(lng)"),
           UIApplication.shared.canOpenURL(appURL) {
            UIApplication.shared.open(appURL)
        } else if let webURL = URL(string: "https://www.google.com/maps/search/?api=1&query=\(lat),\(lng)") {
            UIApplication.shared.open(webURL)
        }
    }

    // MARK: - 7. Cinematic 3D Putar Jejak Engine

    private func startReplay() {
        let list = chronologicalPins
        guard !list.isEmpty else { return }
        if layerMode == .live || layerMode == .landmarks {
            layerMode = .memories
        }
        withAnimation(.easeOut(duration: 0.22)) {
            selectedProfile = nil
            selectedLandmark = nil
            selectedPlace = nil
            selectedHistoryTrip = nil
            sheetDetent = .compact
            isReplaying = true
            isReplayPaused = false
            replayStepIndex = 0
        }
        focusReplayStop(index: 0)
        scheduleReplayLoop()
    }

    private func focusReplayStop(index: Int) {
        let list = chronologicalPins
        guard list.indices.contains(index) else { return }
        let pin = list[index]
        replayStepIndex = index
        selectedPin = pin
        SoundEngine.shared.playTap()
        let heading = Double((index * 28) % 360)
        fly3DCamera(
            to: CLLocationCoordinate2D(latitude: pin.lat, longitude: pin.lng),
            distance: 980,
            pitch: 52,
            heading: heading
        )
    }

    private func scheduleReplayLoop() {
        replayTask?.cancel()
        replayTask = Task {
            while !Task.isCancelled && isReplaying && !isReplayPaused {
                let delayMs = Int(2500.0 / max(1.0, replaySpeed))
                try? await Task.sleep(for: .milliseconds(delayMs))
                if Task.isCancelled || !isReplaying || isReplayPaused { break }
                let nextIdx = replayStepIndex + 1
                if chronologicalPins.indices.contains(nextIdx) {
                    focusReplayStop(index: nextIdx)
                } else {
                    isReplayPaused = true
                    break
                }
            }
        }
    }

    private func stepReplay(by delta: Int) {
        let nextIdx = replayStepIndex + delta
        guard chronologicalPins.indices.contains(nextIdx) else { return }
        focusReplayStop(index: nextIdx)
        if !isReplayPaused {
            scheduleReplayLoop()
        }
    }

    private func toggleReplayPause() {
        if isReplayPaused {
            if replayStepIndex + 1 >= chronologicalPins.count {
                focusReplayStop(index: 0)
            }
            isReplayPaused = false
            scheduleReplayLoop()
        } else {
            isReplayPaused = true
            replayTask?.cancel()
        }
    }

    private func stopReplay() {
        replayTask?.cancel()
        replayTask = nil
        withAnimation(.easeOut(duration: 0.20)) {
            isReplaying = false
            isReplayPaused = false
            selectedPin = nil
        }
        fitMapToCouple()
    }
}
