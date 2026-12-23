import SaveroSoffieShared
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Shared Timeline Provider (Zero-Latency Local App Group Read + 20-Min Periodic Refresh)

struct CoupleWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let instantImageData: Data?
}

struct CoupleTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> CoupleWidgetEntry {
        CoupleWidgetEntry(date: Date(), snapshot: .placeholder, instantImageData: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (CoupleWidgetEntry) -> Void) {
        let snap = WidgetSharedVault.loadSnapshot() ?? .placeholder
        let img = context.isPreview ? nil : WidgetSharedVault.loadInstantPhotoData()
        completion(CoupleWidgetEntry(date: Date(), snapshot: snap, instantImageData: img))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CoupleWidgetEntry>) -> Void) {
        let now = Date()
        let snap = WidgetSharedVault.loadSnapshot() ?? .placeholder
        let img = WidgetSharedVault.loadInstantPhotoData()
        let entry = CoupleWidgetEntry(date: now, snapshot: snap, instantImageData: img)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 20, to: now) ?? now.addingTimeInterval(1200)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

// MARK: - Quiet Theme-Synced Heart Meter Bar (Unslop: 4px Rhythm, Tabular Figures, One Accent)

private struct WidgetHeartBarRow: View {
    let name: String
    let pct: Int
    let theme: WidgetThemeTokens
    let scheme: ColorScheme
    let compact: Bool

    private var ratio: CGFloat {
        CGFloat(min(100, max(0, pct))) / 100.0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(name)
                    .font(.system(size: compact ? 11 : 12, weight: .medium))
                    .foregroundStyle(theme.secondaryInk(for: scheme))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(pct)%")
                    .font(.system(size: compact ? 11 : 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(pct >= 100 ? theme.accent : theme.ink(for: scheme))
                    .widgetAccentable(pct >= 100)
            }

            GeometryReader { geo in
                let fillW = max(ratio > 0 ? 4 : 0, geo.size.width * ratio)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(theme.surface2(for: scheme))
                    Capsule()
                        .fill(theme.accent)
                        .frame(width: fillW)
                        .widgetAccentable()
                }
            }
            .frame(height: compact ? 4 : 5)
        }
    }
}

// MARK: - 1. Home Screen Small: Couple Pulse (Streak + Shared Heart Meter + Live Distance)

struct CouplePulseWidget: Widget {
    let kind = "CouplePulseWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CoupleTimelineProvider()) { entry in
            CouplePulseWidgetView(entry: entry)
        }
        .configurationDisplayName("Couple Pulse")
        .description("Streak harian, Heart Meter berdua, dan jarak pasangan sesuai tema aplikasi.")
        .supportedFamilies([.systemSmall])
    }
}

private struct CouplePulseWidgetView: View {
    @Environment(\.colorScheme) private var scheme
    let entry: CoupleWidgetEntry

    private var snap: WidgetSnapshot { entry.snapshot }
    private var t: WidgetThemeTokens { snap.theme }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top Row: Partner Name + Quiet Presence Dot + Tabular Distance
            HStack(spacing: 6) {
                Circle()
                    .fill(snap.partnerIsNearby ? Color(red: 0.20, green: 0.66, blue: 0.43) : t.accent)
                    .frame(width: 6, height: 6)
                    .widgetAccentable()

                Text(snap.partnerName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(t.ink(for: scheme))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let dist = snap.formattedDistance {
                    Text(dist)
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(t.mutedInk(for: scheme))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            // Center Moment: Crisp Tabular Streak Figure
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(snap.streakDays)")
                    .font(.system(size: 32, weight: .semibold).monospacedDigit())
                    .foregroundStyle(t.ink(for: scheme))
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                Text("hari")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(t.secondaryInk(for: scheme))
            }

            Spacer(minLength: 8)

            Rectangle()
                .fill(t.hairline(for: scheme))
                .frame(height: 0.5)
                .padding(.bottom, 8)

            // Bottom Moment: Two-Row Shared Heart Meter
            VStack(spacing: 6) {
                WidgetHeartBarRow(name: "Savero", pct: snap.saveroHeartPct, theme: t, scheme: scheme, compact: true)
                WidgetHeartBarRow(name: "Soffie", pct: snap.soffieHeartPct, theme: t, scheme: scheme, compact: true)
            }
        }
        .widgetURL(URL(string: "saverosoffie://kita"))
        .containerBackground(for: .widget) {
            t.canvas(for: scheme)
        }
    }
}

// MARK: - 2. Home Screen Medium: Kita & Chat (Asymmetric 2-Column Split, Quiet Hairline)

struct CoupleOverviewWidget: Widget {
    let kind = "CoupleOverviewWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CoupleTimelineProvider()) { entry in
            CoupleOverviewWidgetView(entry: entry)
        }
        .configurationDisplayName("Kita & Chat")
        .description("Streak, Heart Meter, jarak pasangan, dan pesan terakhir dalam satu kartu.")
        .supportedFamilies([.systemMedium])
    }
}

private struct CoupleOverviewWidgetView: View {
    @Environment(\.colorScheme) private var scheme
    let entry: CoupleWidgetEntry

    private var snap: WidgetSnapshot { entry.snapshot }
    private var t: WidgetThemeTokens { snap.theme }

    private var locationSubtitle: String {
        var parts: [String] = []
        if let dist = snap.formattedDistance { parts.append(dist) }
        if let area = snap.partnerAreaLabel, !area.isEmpty { parts.append(area) }
        return parts.isEmpty ? "Lokasi aktif" : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            // Left Column (~44%): Streak + Heart Meter -> Links to Kita
            Link(destination: URL(string: "saverosoffie://kita")!) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(snap.partnerIsNearby ? Color(red: 0.20, green: 0.66, blue: 0.43) : t.accent)
                            .frame(width: 6, height: 6)
                            .widgetAccentable()
                        Text(snap.partnerName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(t.ink(for: scheme))
                            .lineLimit(1)
                    }

                    Text(locationSubtitle)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(t.mutedInk(for: scheme))
                        .lineLimit(1)
                        .padding(.top, 2)

                    Spacer(minLength: 6)

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(snap.streakDays)")
                            .font(.system(size: 26, weight: .semibold).monospacedDigit())
                            .foregroundStyle(t.ink(for: scheme))
                        Text("hari")
                            .font(.system(size: 12))
                            .foregroundStyle(t.secondaryInk(for: scheme))
                    }

                    Spacer(minLength: 6)

                    VStack(spacing: 6) {
                        WidgetHeartBarRow(name: "Savero", pct: snap.saveroHeartPct, theme: t, scheme: scheme, compact: true)
                        WidgetHeartBarRow(name: "Soffie", pct: snap.soffieHeartPct, theme: t, scheme: scheme, compact: true)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(width: 124)

            Rectangle()
                .fill(t.hairline(for: scheme))
                .frame(width: 0.5)
                .padding(.vertical, 2)

            // Right Column (~56%): Latest Partner Message -> Links to Partner Chat
            Link(destination: URL(string: "saverosoffie://chat")!) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Pesan terakhir")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(t.mutedInk(for: scheme))
                        Spacer(minLength: 4)
                        if let time = snap.lastChatTimeLabel, !time.isEmpty {
                            Text(time)
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(t.mutedInk(for: scheme))
                        }
                    }

                    if let bodyText = snap.lastChatBody, !bodyText.isEmpty {
                        if let sender = snap.lastChatSender, !sender.isEmpty {
                            Text(sender)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(t.ink(for: scheme))
                                .lineLimit(1)
                        }

                        Text(bodyText)
                            .font(.system(size: 13))
                            .foregroundStyle(t.secondaryInk(for: scheme))
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Belum ada pesan baru")
                            .font(.system(size: 13))
                            .foregroundStyle(t.secondaryInk(for: scheme))
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 4) {
                        Text("Buka chat")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(t.accent)
                            .widgetAccentable()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(t.accent)
                            .widgetAccentable()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .containerBackground(for: .widget) {
            t.canvas(for: scheme)
        }
    }
}

// MARK: - 3. Home Screen Instant Photo Widget (Full-Bleed Real Photo Moment, Quiet Scrim)

struct InstantPhotoWidget: Widget {
    let kind = "InstantPhotoWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CoupleTimelineProvider()) { entry in
            InstantPhotoWidgetView(entry: entry)
        }
        .configurationDisplayName("Instant Hari Ini")
        .description("Foto momen Instant terbaru dari pasangan langsung di layar utama.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

private struct InstantPhotoWidgetView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family
    let entry: CoupleWidgetEntry

    private var snap: WidgetSnapshot { entry.snapshot }
    private var t: WidgetThemeTokens { snap.theme }

    private var instantUIImage: UIImage? {
        guard let data = entry.instantImageData else { return nil }
        return UIImage(data: data)
    }

    var body: some View {
        Group {
            if instantUIImage != nil {
                VStack(alignment: .leading, spacing: 4) {
                    Spacer(minLength: 0)

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(snap.instantAuthor ?? snap.partnerName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if let time = snap.instantTimeLabel, !time.isEmpty {
                            Text(time)
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.80))
                        }
                    }

                    if let cap = snap.instantCaption, !cap.isEmpty {
                        Text(cap)
                            .font(.system(size: family == .systemSmall ? 12 : 13, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .lineLimit(family == .systemSmall ? 2 : 1)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "camera")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(t.mutedInk(for: scheme))

                    Spacer(minLength: 0)

                    Text("Instant")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(t.mutedInk(for: scheme))

                    Text("Belum ada foto hari ini")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(t.ink(for: scheme))
                        .lineLimit(2)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .widgetURL(URL(string: "saverosoffie://instant"))
        .containerBackground(for: .widget) {
            if let img = instantUIImage {
                ZStack(alignment: .bottom) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.22), Color.black.opacity(0.68)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                }
            } else {
                t.canvas(for: scheme)
            }
        }
    }
}

// MARK: - 4. Lock Screen Accessory Widgets (Circular Heart, Rectangular Distance/Streak, Inline)

struct CoupleLockScreenWidget: Widget {
    let kind = "CoupleLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CoupleTimelineProvider()) { entry in
            CoupleLockScreenWidgetView(entry: entry)
        }
        .configurationDisplayName("Status Berdua")
        .description("Ringkasan Heart Meter, streak, dan jarak pasangan di Layar Kunci.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct CoupleLockScreenWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CoupleWidgetEntry

    private var snap: WidgetSnapshot { entry.snapshot }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(snap.combinedHeartPct), in: 0...100) {
                    Image(systemName: "heart.fill")
                } currentValueLabel: {
                    Text("\(snap.combinedHeartPct)")
                        .font(.system(size: 14, weight: .semibold).monospacedDigit())
                }
                .gaugeStyle(.accessoryCircular)
                .widgetURL(URL(string: "saverosoffie://kita"))

            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text("\(snap.partnerName) · \(snap.streakDays) hari")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .lineLimit(1)
                    }

                    if let dist = snap.formattedDistance {
                        let area = snap.partnerAreaLabel.map { $0.isEmpty ? "" : " · \($0)" } ?? ""
                        Text("\(dist)\(area)")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Text("Hati \(snap.saveroHeartPct)% · \(snap.soffieHeartPct)%")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .widgetURL(URL(string: "saverosoffie://peta"))

            case .accessoryInline:
                if let dist = snap.formattedDistance {
                    Text("\(snap.streakDays) hari · \(dist)")
                        .monospacedDigit()
                } else {
                    Text("\(snap.streakDays) hari · Hati \(snap.combinedHeartPct)%")
                        .monospacedDigit()
                }

            default:
                EmptyView()
            }
        }
        .containerBackground(for: .widget) {
            Color.clear
        }
    }
}
