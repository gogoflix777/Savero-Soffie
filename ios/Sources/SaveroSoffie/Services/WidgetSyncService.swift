import Foundation
import SaveroSoffieShared
import UIKit
import WidgetKit

/// Bridges live couple state + active ThemeEngine palette into the shared App Group vault
/// so Home Screen, Lock Screen, and Control Center widgets always mirror the real app 1:1.
@MainActor
final class WidgetSyncService {
    static let shared = WidgetSyncService()

    private var debounceTask: Task<Void, Never>?
    private var lastSyncedInstantId: String?
    private var lastSnapshotSignature: String = ""

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        df.locale = Locale(identifier: "id_ID")
        return df
    }()

    func scheduleSync(from store: AppStore, immediate: Bool = false) {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            if !immediate {
                try? await Task.sleep(for: .milliseconds(400))
            }
            guard !Task.isCancelled else { return }
            await self?.performSync(from: store)
        }
    }

    private func performSync(from store: AppStore) async {
        guard store.isAuthenticated else { return }

        let active = store.activeProfile
        let partner = active.partner
        let partnerName = store.partnerDisplayName

        let saveroPct = min(100, max(0, Int(round(store.coupleHub.heartProgress[.savero] ?? 0))))
        let soffiePct = min(100, max(0, Int(round(store.coupleHub.heartProgress[.soffie] ?? 0))))
        let streak = store.coupleHub.streakDays
        let qualified = store.coupleHub.isTodayQualified

        let partnerLoc = store.locationMap.liveLocations[partner]
        let distKm = store.locationMap.coupleDirectDistanceMeters.map { $0 / 1000.0 }
        let areaLabel = partnerLoc?.areaLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let batteryPct = partnerLoc?.batteryPct
        let isNearby = store.locationMap.isCoupleNearbyNow

        // Latest visible non-expired message in couple chat
        let latestMsg = store.chat.lastVisibleMessage(for: .partner)
        let lastChatSender: String? = latestMsg.map { msg in
            if msg.senderRole == active.rawValue { return "Kamu" }
            if msg.senderRole == partner.rawValue { return partnerName }
            return msg.senderRole
        }
        let lastChatBody: String? = latestMsg?.previewSnippet.trimmingCharacters(in: .whitespacesAndNewlines)
        let lastChatTime: String? = latestMsg.map { Self.timeFormatter.string(from: $0.createdDate) }

        // Latest non-expired Instant (prefer partner's latest Instant first, else own latest)
        let now = Date()
        let activeInstants = store.coupleHub.dailyCheckins.filter { checkin in
            guard let exp = ISO8601Cache.date(from: checkin.expiresAt) else { return true }
            return exp > now
        }
        let partnerInstants = activeInstants.filter { $0.profile == partner }
        let pickedInstant = (partnerInstants.isEmpty ? activeInstants : partnerInstants)
            .sorted { $0.createdAt > $1.createdAt }
            .first

        var instantHasPhoto = false
        if let picked = pickedInstant {
            let photoURL = picked.thumbURL ?? picked.photoURL
            if let photoURL {
                if lastSyncedInstantId != picked.id || WidgetSharedVault.loadInstantPhotoData() == nil {
                    if let thumbData = await Self.fetchDownsampledJPEG(from: photoURL, maxDimension: 520) {
                        WidgetSharedVault.saveInstantPhotoData(thumbData)
                        lastSyncedInstantId = picked.id
                        instantHasPhoto = true
                    } else {
                        instantHasPhoto = WidgetSharedVault.loadInstantPhotoData() != nil
                    }
                } else {
                    instantHasPhoto = true
                }
            } else {
                WidgetSharedVault.saveInstantPhotoData(nil)
                lastSyncedInstantId = picked.id
            }
        } else if lastSyncedInstantId != nil {
            WidgetSharedVault.saveInstantPhotoData(nil)
            lastSyncedInstantId = nil
        }

        let instantAuthor: String? = pickedInstant.map { $0.profile == partner ? partnerName : active.rawValue }
        let instantCaption: String? = pickedInstant?.diaryText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let instantTime: String? = pickedInstant.flatMap { ISO8601Cache.date(from: $0.createdAt) }.map {
            Self.timeFormatter.string(from: $0)
        }

        let themeTokens = Self.buildThemeTokens()

        let snapshot = WidgetSnapshot(
            activeProfile: active.rawValue,
            partnerName: partnerName,
            streakDays: streak,
            isTodayQualified: qualified,
            saveroHeartPct: saveroPct,
            soffieHeartPct: soffiePct,
            partnerDistanceKm: distKm,
            partnerAreaLabel: areaLabel,
            partnerBatteryPct: batteryPct,
            partnerIsNearby: isNearby,
            lastChatSender: lastChatSender,
            lastChatBody: lastChatBody,
            lastChatTimeLabel: lastChatTime,
            instantAuthor: instantAuthor,
            instantCaption: instantCaption,
            instantTimeLabel: instantTime,
            instantHasPhoto: instantHasPhoto,
            theme: themeTokens,
            updatedAt: now
        )

        let distSig: String = snapshot.formattedDistance ?? ""
        let areaSig: String = areaLabel ?? ""
        let latestMsgSig: String = latestMsg?.id ?? ""
        let instantIdSig: String = pickedInstant?.id ?? ""
        let lightHexSig: String = themeTokens.lightCanvasHex ?? ""
        let darkHexSig: String = themeTokens.darkCanvasHex ?? ""
        let sigParts: [String] = [
            snapshot.partnerName,
            "\(streak)",
            "\(saveroPct):\(soffiePct)",
            distSig,
            areaSig,
            latestMsgSig,
            instantIdSig,
            "\(instantHasPhoto)",
            themeTokens.modeRaw,
            themeTokens.canvasHex,
            themeTokens.accentHex,
            lightHexSig,
            darkHexSig
        ]
        let sig = sigParts.joined(separator: "|")

        guard sig != lastSnapshotSignature else { return }
        lastSnapshotSignature = sig

        WidgetSharedVault.saveSnapshot(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func buildThemeTokens() -> WidgetThemeTokens {
        let engine = ThemeEngine.shared
        let activePal = engine.palette
        let surfaceOverride = engine.useCustomSurface ? engine.customSurfaceRGB : nil

        let lightPal = DerivedPalette.derive(
            primary: engine.lightPrimaryRGB,
            accent: engine.accentRGB,
            secondary: engine.secondaryAccentRGB,
            surfaceOverride: surfaceOverride
        )
        let darkPal = DerivedPalette.derive(
            primary: engine.darkPrimaryRGB,
            accent: engine.accentRGB,
            secondary: engine.secondaryAccentRGB,
            surfaceOverride: surfaceOverride
        )

        return WidgetThemeTokens(
            modeRaw: engine.themeMode.rawValue,
            isLight: activePal.isLight,
            canvasHex: activePal.canvas.hexString,
            surfaceHex: activePal.surface.hexString,
            surface2Hex: activePal.surface2.hexString,
            inkHex: activePal.ink.hexString,
            secondaryInkHex: activePal.secondaryInk.hexString,
            mutedInkHex: activePal.mutedInk.hexString,
            accentHex: activePal.accent.hexString,
            accentInkHex: activePal.accentInk.hexString,
            secondaryAccentHex: activePal.secondaryAccent.hexString,
            lightCanvasHex: lightPal.canvas.hexString,
            lightSurfaceHex: lightPal.surface.hexString,
            lightSurface2Hex: lightPal.surface2.hexString,
            lightInkHex: lightPal.ink.hexString,
            lightSecondaryInkHex: lightPal.secondaryInk.hexString,
            lightMutedInkHex: lightPal.mutedInk.hexString,
            darkCanvasHex: darkPal.canvas.hexString,
            darkSurfaceHex: darkPal.surface.hexString,
            darkSurface2Hex: darkPal.surface2.hexString,
            darkInkHex: darkPal.ink.hexString,
            darkSecondaryInkHex: darkPal.secondaryInk.hexString,
            darkMutedInkHex: darkPal.mutedInk.hexString
        )
    }

    private static func fetchDownsampledJPEG(from url: URL, maxDimension: CGFloat) async -> Data? {
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let image = UIImage(data: data) else {
            return nil
        }

        let maxSide = max(image.size.width, image.size.height)
        guard maxSide > 0 else { return nil }
        let scale = min(1.0, maxDimension / maxSide)
        let targetSize = CGSize(
            width: max(1, round(image.size.width * scale)),
            height: max(1, round(image.size.height * scale))
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let rendered = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.jpegData(compressionQuality: 0.80)
    }
}
