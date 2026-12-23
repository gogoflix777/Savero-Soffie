import Foundation

/// Auto-discovers the active App Group container across Free Apple ID (`group.com.saverosoffie.app.<TEAMID>`)
/// and Paid Developer ID (`group.com.saverosoffie.app`) by inspecting `embedded.mobileprovision` at runtime.
public enum WidgetSharedVault {
    public static let baseGroupID = "group.com.saverosoffie.app"
    private static let snapshotFilename = "widget_snapshot.json"
    private static let instantImageFilename = "widget_instant_thumb.jpg"
    private static let defaultsKey = "ss_widget_snapshot_v1"

    public static func resolvedAppGroupID() -> String? {
        // 1. Inspect signed embedded.mobileprovision entitlements directly (works for ANY Free or Paid Apple ID!)
        if let provisioned = readProvisionedAppGroupID(),
           FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: provisioned) != nil {
            return provisioned
        }

        // 2. Try base un-suffixed App Group ID
        if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: baseGroupID) != nil {
            return baseGroupID
        }

        // 3. Try team-suffixed App Group derived from xtool-rewritten bundle ID (`com.saverosoffie.app.<TEAMID>`)
        if let bundleId = Bundle.main.bundleIdentifier {
            let parts = bundleId.split(separator: ".")
            if let last = parts.last, last.count == 10, last.allSatisfy({ $0.isUppercase || $0.isNumber }) {
                let candidate = "\(baseGroupID).\(last)"
                if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate) != nil {
                    return candidate
                }
            }
        }

        return nil
    }

    public static func containerDirectoryURL() -> URL? {
        guard let groupId = resolvedAppGroupID() else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)
    }

    public static func saveSnapshot(_ snapshot: WidgetSnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }

        if let dir = containerDirectoryURL() {
            let fileURL = dir.appendingPathComponent(snapshotFilename)
            try? data.write(to: fileURL, options: [.atomic])
        }

        if let groupId = resolvedAppGroupID(), let defaults = UserDefaults(suiteName: groupId) {
            defaults.set(data, forKey: defaultsKey)
        }
    }

    public static func loadSnapshot() -> WidgetSnapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let dir = containerDirectoryURL() {
            let fileURL = dir.appendingPathComponent(snapshotFilename)
            if let data = try? Data(contentsOf: fileURL),
               let parsed = try? decoder.decode(WidgetSnapshot.self, from: data) {
                return parsed
            }
        }

        if let groupId = resolvedAppGroupID(),
           let defaults = UserDefaults(suiteName: groupId),
           let data = defaults.data(forKey: defaultsKey),
           let parsed = try? decoder.decode(WidgetSnapshot.self, from: data) {
            return parsed
        }

        return nil
    }

    public static func saveInstantPhotoData(_ jpegData: Data?) {
        guard let dir = containerDirectoryURL() else { return }
        let fileURL = dir.appendingPathComponent(instantImageFilename)
        if let jpegData, !jpegData.isEmpty {
            try? jpegData.write(to: fileURL, options: [.atomic])
        } else {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    public static func loadInstantPhotoData() -> Data? {
        guard let dir = containerDirectoryURL() else { return nil }
        let fileURL = dir.appendingPathComponent(instantImageFilename)
        return try? Data(contentsOf: fileURL)
    }

    private static func readProvisionedAppGroupID() -> String? {
        guard let provURL = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let rawData = try? Data(contentsOf: provURL),
              let rawText = String(data: rawData, encoding: .isoLatin1),
              let xmlStart = rawText.range(of: "<?xml"),
              let xmlEnd = rawText.range(of: "</plist>") else {
            return nil
        }

        let plistXML = String(rawText[xmlStart.lowerBound..<xmlEnd.upperBound])
        guard let xmlData = plistXML.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: xmlData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String],
              let first = groups.first, !first.isEmpty else {
            return nil
        }
        return first
    }
}
