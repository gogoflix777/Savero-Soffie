import SwiftUI
import UIKit

@main
struct SaveroSoffieApp: App {
    @UIApplicationDelegateAdaptor(AppOrientationDelegate.self) private var orientationDelegate
    @State private var store = AppStore()
    @State private var theme = ThemeEngine.shared

    init() {
        // Balanced 32 MB RAM / 192 MB disk URLCache tailored for iPhone XR (3 GB RAM) & iPhone 13 (4 GB RAM)
        URLCache.shared = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 192 * 1024 * 1024,
            directory: nil
        )
        _ = ThermalGuard.shared
        // Universal WhatsApp / iOS interactive scroll-to-dismiss keyboard across EVERY ScrollView in the app!
        UIScrollView.appearance().keyboardDismissMode = .interactive
        _ = KeyboardManager.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(store.session)
                .environment(store.router)
                .environment(store.chat)
                .environment(store.locationMap)
                .environment(store.coupleHub)
                .environment(store.agendaCycle)
                .environment(store.musicLibrary)
                .environment(store.realtime)
                .environment(theme)
                .preferredColorScheme(theme.preferredColorSchemeOverride)
                .tint(theme.accent)
                .onOpenURL { url in
                    Task {
                        await store.handleIncomingURL(url)
                    }
                }
        }
    }
}
