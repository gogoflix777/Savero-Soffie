import AppIntents
import SwiftUI
import WidgetKit

// MARK: - iOS 18+ Control Center Quick Controls (Isi Hati, Chat Pasangan, Peta Live)

@available(iOS 18.0, *)
struct OpenIsiHatiControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Isi Hati"
    static let description = IntentDescription("Buka ruang Kita untuk mengisi Heart Meter.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "saverosoffie://kita")!))
    }
}

@available(iOS 18.0, *)
struct OpenChatPasanganControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Chat Pasangan"
    static let description = IntentDescription("Langsung buka ruang obrolan bersama pasangan.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "saverosoffie://chat")!))
    }
}

@available(iOS 18.0, *)
struct OpenPetaLiveControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Peta Live"
    static let description = IntentDescription("Buka peta lokasi pasangan secara langsung.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "saverosoffie://peta")!))
    }
}

@available(iOS 18.0, *)
struct IsiHatiControl: ControlWidget {
    let kind = "com.saverosoffie.control.isihati"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: kind) {
            ControlWidgetButton(action: OpenIsiHatiControlIntent()) {
                Label("Isi Hati", systemImage: "heart.fill")
            }
        }
        .displayName("Isi Hati")
        .description("Buka Heart Meter Savero & Soffie.")
    }
}

@available(iOS 18.0, *)
struct ChatPasanganControl: ControlWidget {
    let kind = "com.saverosoffie.control.chat"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: kind) {
            ControlWidgetButton(action: OpenChatPasanganControlIntent()) {
                Label("Chat Pasangan", systemImage: "message.fill")
            }
        }
        .displayName("Chat Pasangan")
        .description("Langsung masuk ke chat pasangan.")
    }
}

@available(iOS 18.0, *)
struct PetaLiveControl: ControlWidget {
    let kind = "com.saverosoffie.control.peta"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: kind) {
            ControlWidgetButton(action: OpenPetaLiveControlIntent()) {
                Label("Peta Live", systemImage: "location.fill")
            }
        }
        .displayName("Peta Live")
        .description("Lihat posisi live pasangan di peta.")
    }
}
