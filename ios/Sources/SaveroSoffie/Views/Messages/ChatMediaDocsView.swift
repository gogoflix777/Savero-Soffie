import SwiftUI
import UIKit

// MARK: - Media, Links & Docs Browser (Exact WhatsApp 3-Segment Screen!)

private enum MediaDocsTab: Int, CaseIterable, Identifiable {
    case media = 0
    case links = 1
    case docs = 2
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .media: return "Media"
        case .links: return "Links"
        case .docs: return "Docs"
        }
    }
}

struct ChatMediaDocsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let thread: ChatThreadKind
    @State private var selectedTab: MediaDocsTab = .media

    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                LiquidGlassSegmentedControl(
                    items: MediaDocsTab.allCases,
                    selection: $selectedTab,
                    title: \.title
                )
                .padding(.horizontal, 18)
                .padding(.top, 8)

                Group {
                    switch selectedTab {
                    case .media: mediaGrid
                    case .links: linksList
                    case .docs: docsList
                    }
                }
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle(AppStrings.t("Media, tautan & dokumen", en: "Media, links and docs"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.accent)
                }
            }
        }
    }

    private var mediaGrid: some View {
        let localPhotos = store.localChatPhotos(for: thread)
        let savedPhotos = store.galleryMemories
        return ScrollView {
            if localPhotos.isEmpty && savedPhotos.isEmpty {
                emptyState(icon: "photo.on.rectangle.angled", text: AppStrings.t("Belum ada foto di obrolan ini.", en: "No photos shared yet."))
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                    ForEach(localPhotos) { item in
                        if let b64 = item.photoBase64, let data = Data(base64Encoded: b64), let img = UIImage(data: data) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .aspectRatio(1, contentMode: .fill)
                                .clipped()
                        }
                    }
                    ForEach(savedPhotos) { mem in
                        if let url = mem.photoURL {
                            CachedRemoteImage(
                                url: url,
                                thumbURL: mem.thumbURL,
                                maxPixelSize: 360,
                                thumbHash: mem.thumbHash
                            ) { img in
                                img.resizable().scaledToFill()
                            } placeholder: {
                                theme.surface
                            }
                            .aspectRatio(1, contentMode: .fill)
                            .clipped()
                        }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 24)
            }
        }
    }

    private var linksList: some View {
        let links = store.sharedLinks(for: thread)
        return ScrollView {
            if links.isEmpty {
                emptyState(icon: "link", text: AppStrings.t("Belum ada tautan yang dikirim.", en: "No links shared yet."))
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(links) { item in
                        Button {
                            Haptics.tap()
                            UIApplication.shared.open(item.url)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "globe")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(theme.accent)
                                    .frame(width: 44, height: 44)
                                    .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.host)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                    Text(item.url.absoluteString)
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.accent)
                                        .lineLimit(1)
                                    Text(item.messageBody)
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.secondaryInk)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(theme.mutedInk)
                            }
                            .padding(12)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    private var docsList: some View {
        let docs = store.sharedDocuments(for: thread)
        return ScrollView {
            if docs.isEmpty {
                emptyState(icon: "doc.text", text: AppStrings.t("Belum ada dokumen yang dikirim.", en: "No documents shared yet."))
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(docs) { doc in
                        Button {
                            Haptics.tap()
                            if let url = doc.attachmentURL {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "doc.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(ThemeEngine.shared.accent)
                                    .frame(width: 44, height: 48)
                                    .background(theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(doc.attachmentName ?? doc.body)
                                        .font(.system(size: 14.5, weight: .semibold))
                                        .foregroundStyle(theme.ink)
                                        .lineLimit(1)
                                    Text(Self.formatSize(doc.attachmentSize ?? 0))
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.secondaryInk)
                                }
                                Spacer()
                                Image(systemName: "arrow.down.circle")
                                    .font(.system(size: 17))
                                    .foregroundStyle(theme.accent)
                            }
                            .padding(12)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    private func emptyState(icon: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 36))
                .foregroundStyle(theme.mutedInk)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(theme.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 90)
    }

    static func formatSize(_ bytes: Int) -> String {
        if bytes <= 0 { return "Dokumen" }
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return "\(bytes / 1024) KB" }
        return String(format: "%.1f MB", Double(bytes) / 1_048_576.0)
    }
}
