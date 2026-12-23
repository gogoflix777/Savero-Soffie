import Foundation

// MARK: - Thread-Safe Reusable ISO-8601 Date Formatter Cache (Eliminates 51+ Inline Allocations)

enum ISO8601Cache {
    private final class LockedFormatters: @unchecked Sendable {
        private let lock = NSLock()
        private let standard: ISO8601DateFormatter
        private let fractional: ISO8601DateFormatter

        init() {
            let std = ISO8601DateFormatter()
            std.formatOptions = [.withInternetDateTime]
            self.standard = std

            let frac = ISO8601DateFormatter()
            frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            self.fractional = frac
        }

        func format(_ date: Date, fractionalSeconds: Bool) -> String {
            lock.lock()
            defer { lock.unlock() }
            return (fractionalSeconds ? fractional : standard).string(from: date)
        }

        func parse(_ string: String) -> Date? {
            lock.lock()
            defer { lock.unlock() }
            return fractional.date(from: string) ?? standard.date(from: string)
        }
    }

    private static let shared = LockedFormatters()

    static func nowString(fractionalSeconds: Bool = false) -> String {
        shared.format(Date(), fractionalSeconds: fractionalSeconds)
    }

    static func string(from date: Date, fractionalSeconds: Bool = false) -> String {
        shared.format(date, fractionalSeconds: fractionalSeconds)
    }

    static func date(from string: String) -> Date? {
        shared.parse(string)
    }
}
