import Foundation
import LocalAuthentication
import Observation
import Supabase
import SwiftUI
import UIKit
import UserNotifications

/// Owns authentication, profile binding, Face ID/PIN lock, Admin Mode, LocalSettings, and global toast banners.
@MainActor
@Observable
final class AppSessionStore {
    var isBootstrapping = true
    var isAuthenticated = false
    var isLocked = true
    var accountProfile: CoupleProfile?
    var activeProfile: CoupleProfile = .soffie
    var isAdminAccount = false
    var adminModeEnabled = false
    var adminPreviewCollisionToken: Int = 0
    var authError: String?
    var bannerMessage: String?
    var settings: LocalSettings = LocalSettings()

    @ObservationIgnored private let adminModeKey = "ss.adminModeEnabled.v1"
    @ObservationIgnored private let settingsKey = "ss_ios_settings_v2"
    @ObservationIgnored private let cachedSessionKey = "ss.cachedHasSession.v1"
    @ObservationIgnored private let cachedProfileKey = "ss.cachedBoundProfile.v1"
    @ObservationIgnored private let cachedAdminKey = "ss.cachedIsAdmin.v1"
    @ObservationIgnored private var isEvaluatingBiometrics = false
    @ObservationIgnored private var didHydrateOnLaunch = false

    var isAdminActive: Bool { isAdminAccount && adminModeEnabled }
    var todayJakarta: String { JakartaDate.todayString() }

    @ObservationIgnored var onAccountHydrated: (() async -> Void)?
    @ObservationIgnored var onSignedOut: (() -> Void)?
    @ObservationIgnored var onProfileSwitched: (() async -> Void)?
    @ObservationIgnored var onGuestModeEnabled: (() -> Void)?

    init() {
        loadLocalSettings()
        restoreCachedIdentityForInstantLaunch()
    }

    private func restoreCachedIdentityForInstantLaunch() {
        guard AppConfig.isSupabaseConfigured else { return }
        let defaults = UserDefaults.standard
        let hasSession = defaults.bool(forKey: cachedSessionKey)
        let cachedProfile = defaults.string(forKey: cachedProfileKey).flatMap(CoupleProfile.init(rawValue:))
        let cachedAdmin = defaults.bool(forKey: cachedAdminKey)
        if hasSession && (cachedProfile != nil || cachedAdmin) {
            isAuthenticated = true
            accountProfile = cachedProfile
            activeProfile = cachedProfile ?? .soffie
            isAdminAccount = cachedAdmin
            adminModeEnabled = cachedAdmin && defaults.bool(forKey: adminModeKey)
            // Zero-Wait Cold Launch: skip splash completely so PinLockView & Face ID fire on frame 1 (0ms)!
            isBootstrapping = false
        }
    }

    private func persistCachedIdentity(profile: CoupleProfile?, isAdmin: Bool) {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: cachedSessionKey)
        defaults.set(profile?.rawValue, forKey: cachedProfileKey)
        defaults.set(isAdmin, forKey: cachedAdminKey)
    }

    private func clearCachedIdentity() {
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: cachedSessionKey)
        defaults.removeObject(forKey: cachedProfileKey)
        defaults.set(false, forKey: cachedAdminKey)
    }

    // MARK: - Local Settings Persistence

    private func loadLocalSettings() {
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(LocalSettings.self, from: data) {
            settings = decoded
        }
    }

    func saveSettings(_ updated: LocalSettings) {
        settings = updated
        if updated.isGuestMode {
            onGuestModeEnabled?()
        }
        if let data = try? JSONEncoder().encode(updated) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }

    // MARK: - Bootstrap & Auth

    func bootstrap() async {
        guard !didHydrateOnLaunch else { return }
        didHydrateOnLaunch = true

        let hadInstantLaunch = !isBootstrapping && isAuthenticated
        if !hadInstantLaunch {
            isBootstrapping = true
        }
        defer { isBootstrapping = false }

        guard AppConfig.isSupabaseConfigured else {
            isAuthenticated = false
            clearCachedIdentity()
            return
        }

        if let session = await SupabaseService.shared.currentSession() {
            isAuthenticated = true
            await hydrateAccount(userId: session.user.id)
        } else {
            isAuthenticated = false
            accountProfile = nil
            isAdminAccount = false
            clearCachedIdentity()
        }
    }

    func signIn(email: String, password: String) async {
        authError = nil
        do {
            let session = try await SupabaseService.shared.signIn(email: email, password: password)
            isAuthenticated = true
            Haptics.success()
            SoundEngine.shared.playSuccess()
            await hydrateAccount(userId: session.user.id)
        } catch {
            Haptics.error()
            authError = "Email atau kata sandi tidak cocok: \(error.localizedDescription)"
        }
    }

    func signInWithGoogle() async {
        authError = nil
        do {
            let session = try await SupabaseService.shared.signInWithGoogle()
            isAuthenticated = true
            Haptics.success()
            await hydrateAccount(userId: session.user.id)
        } catch {
            Haptics.error()
            authError = "Login Google gagal: \(error.localizedDescription)"
        }
    }

    func handleAuthCallbackURL(_ url: URL) async {
        await SupabaseService.shared.handleAuthCallbackURL(url)
        if let session = await SupabaseService.shared.currentSession() {
            isAuthenticated = true
            await hydrateAccount(userId: session.user.id)
        }
    }

    func claimProfile(_ profile: CoupleProfile) async {
        authError = nil
        do {
            let bound = try await SupabaseService.shared.claimProfile(profile)
            accountProfile = bound
            activeProfile = bound
            Haptics.success()
            await onAccountHydrated?()
        } catch {
            Haptics.error()
            authError = error.localizedDescription
        }
    }

    func signOut() async {
        onSignedOut?()
        await SupabaseService.shared.signOut()
        clearCachedIdentity()
        didHydrateOnLaunch = false
        isAuthenticated = false
        accountProfile = nil
        isAdminAccount = false
        adminModeEnabled = false
        UserDefaults.standard.set(false, forKey: adminModeKey)
        isLocked = true
    }

    func hydrateAccount(userId: UUID) async {
        do {
            async let profileTask = SupabaseService.shared.getBoundProfile(userId: userId)
            async let adminTask = SupabaseService.shared.getAppAdminStatus()
            let (profile, isAdmin) = (try await profileTask, await adminTask)

            accountProfile = profile
            isAdminAccount = isAdmin
            #if targetEnvironment(simulator)
            if isAdmin && profile == nil {
                adminModeEnabled = true
                UserDefaults.standard.set(true, forKey: adminModeKey)
            } else {
                adminModeEnabled = isAdmin && UserDefaults.standard.bool(forKey: adminModeKey)
            }
            #else
            adminModeEnabled = isAdmin && UserDefaults.standard.bool(forKey: adminModeKey)
            #endif
            if let profile {
                activeProfile = profile
            }
            if profile != nil || isAdmin {
                persistCachedIdentity(profile: profile, isAdmin: isAdmin)
                // Hydrate data non-blocking so Splash / Face ID NEVER waits for network queries!
                Task { [weak self] in
                    await self?.onAccountHydrated?()
                }
            }
        } catch {
            authError = "Gagal memuat profil: \(error.localizedDescription)"
        }
    }

    // MARK: - Biometrics

    func authenticateWithBiometrics() async -> Bool {
        guard settings.useFaceID, isLocked, !isEvaluatingBiometrics else { return false }
        isEvaluatingBiometrics = true
        defer { isEvaluatingBiometrics = false }

        let context = LAContext()
        context.localizedFallbackTitle = AppStrings.t("Pakai PIN", en: "Use PIN")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return false
        }
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Buka ruang privat Savero & Soffie"
            )
            if success {
                Haptics.success()
                SoundEngine.shared.playSuccess()
                withAnimation(.easeOut(duration: 0.24)) {
                    isLocked = false
                }
            }
            return success
        } catch {
            return false
        }
    }

    // MARK: - Admin Mode & Feature Test Lab (Strictly Savero / public.app_admins Only)

    func setAdminModeEnabled(_ enabled: Bool) {
        guard isAdminAccount else { return }
        adminModeEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: adminModeKey)
        if !enabled, let own = accountProfile, activeProfile != own {
            activeProfile = own
            Task {
                await onProfileSwitched?()
            }
        }
        Haptics.selection()
        showBanner(enabled
                   ? AppStrings.t("Mode Admin aktif — semua akses uji fitur terbuka", en: "Admin Mode on — all test controls unlocked")
                   : AppStrings.t("Mode Admin dimatikan", en: "Admin Mode off"))
    }

    func switchAdminProfile(to target: CoupleProfile) async {
        guard isAdminActive else { return }
        activeProfile = target
        Haptics.selection()
        await onProfileSwitched?()
        showBanner(AppStrings.t("Simulasi profil aktif: \(target.rawValue)", en: "Simulating profile: \(target.rawValue)"))
    }

    func adminTriggerLocalTestNotification() {
        guard isAdminActive else { return }
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            guard granted else {
                Haptics.warning()
                showBanner(AppStrings.t("Izin notifikasi iOS belum aktif", en: "iOS notification permission needed"))
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "Savero & Soffie · Admin Test"
            content.body = AppStrings.t("Notifikasi lokal iOS aktif dan bekerja normal.", en: "Local iOS notifications are working properly.")
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "admin-test-\(UUID().uuidString)", content: content, trigger: trigger))
            Haptics.success()
            showBanner(AppStrings.t("Notifikasi lokal dijadwalkan (3 detik)...", en: "Local notification scheduled (3s)..."))
        }
    }

    func adminPreviewTwoHeartsOverlay() {
        guard isAdminActive else { return }
        Haptics.success()
        adminPreviewCollisionToken += 1
    }

    func adminClearImageCache() {
        guard isAdminActive else { return }
        RemoteImageCache.shared.clearAll()
        URLCache.shared.removeAllCachedResponses()
        Haptics.tap()
        showBanner(AppStrings.t("Cache gambar RAM & disk dibersihkan", en: "RAM & disk image cache cleared"))
    }

    // MARK: - Gravi Pure-Black Notch-Blob In-App Notification

    func showBanner(_ message: String) {
        let cleaned = message
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
        guard !cleaned.isEmpty else { return }
        bannerMessage = cleaned
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if bannerMessage == cleaned {
                bannerMessage = nil
            }
        }
    }
}
