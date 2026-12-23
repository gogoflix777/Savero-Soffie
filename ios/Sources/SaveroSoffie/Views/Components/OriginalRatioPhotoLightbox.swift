import SwiftUI

// MARK: - Full-Screen Original Aspect-Ratio Photo Lightbox (Pinch/Double-Tap Zoom + Save/Unsave + Delete)

struct OriginalRatioPhotoLightbox: View {
    @Environment(\.dismiss) private var dismiss

    let url: URL?
    var thumbURL: URL? = nil
    var thumbHash: String? = nil
    let caption: String
    let subtitle: String?
    var story: String? = nil
    let isSavedToMemory: Bool?
    let onToggleSaveMemory: (() -> Void)?
    let onDelete: (() -> Void)?
    var isGeneratingStory: Bool = false
    var onGenerateStory: (() -> Void)? = nil

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var showDeleteConfirm = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Original Aspect Ratio Image with Smooth Pinch + Double-Tap Zoom
            Group {
                if let url {
                    CachedRemoteImage(
                        url: url,
                        thumbURL: thumbURL,
                        maxPixelSize: nil,
                        thumbHash: thumbHash
                    ) { img in
                        img
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .scaleEffect(scale)
                            .offset(offset)
                            .gesture(
                                MagnificationGesture()
                                    .onChanged { value in
                                        let next = lastScale * value
                                        scale = min(max(next, 1.0), 4.0)
                                    }
                                    .onEnded { _ in
                                        if scale <= 1.05 {
                                            withAnimation(GraviMotion.ui) {
                                                scale = 1.0
                                                lastScale = 1.0
                                                offset = .zero
                                                lastOffset = .zero
                                            }
                                        } else {
                                            lastScale = scale
                                        }
                                    }
                            )
                            .simultaneousGesture(
                                DragGesture()
                                    .onChanged { value in
                                        guard scale > 1.05 else { return }
                                        offset = CGSize(
                                            width: lastOffset.width + value.translation.width,
                                            height: lastOffset.height + value.translation.height
                                        )
                                    }
                                    .onEnded { _ in
                                        lastOffset = offset
                                    }
                            )
                            .onTapGesture(count: 2) {
                                Haptics.tap()
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                                    if scale > 1.2 {
                                        scale = 1.0
                                        lastScale = 1.0
                                        offset = .zero
                                        lastOffset = .zero
                                    } else {
                                        scale = 2.4
                                        lastScale = 2.4
                                    }
                                }
                            }
                    } placeholder: {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.1)
                    }
                }
            }

            // Top & Bottom Floating Glass Controls
            VStack {
                HStack {
                    Button {
                        Haptics.tap()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .buttonStyle(GelatinousPressStyle(scale: 0.90))

                    Spacer()

                    HStack(spacing: 10) {
                        if let isSaved = isSavedToMemory, let onToggleSaveMemory {
                            Button {
                                Haptics.medium()
                                onToggleSaveMemory()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: isSaved ? "heart.slash.fill" : "heart.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(isSaved ? .white : ThemeEngine.shared.accent)
                                    Text(isSaved
                                         ? AppStrings.t("Batal Simpan", en: "Unsave")
                                         : AppStrings.t("Simpan Memori", en: "Save Memory"))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(.ultraThinMaterial, in: Capsule())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.94))
                        }

                        if onDelete != nil {
                            Button {
                                Haptics.warning()
                                showDeleteConfirm = true
                            } label: {
                                Image(systemName: "trash.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.red)
                                    .frame(width: 40, height: 40)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.90))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                Spacer()

                if !caption.isEmpty || (subtitle?.isEmpty == false) || (story?.isEmpty == false) || onGenerateStory != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        if let story, !story.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(AppStrings.t("Catatan Mimo", en: "Mimo's Note"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.62))
                                Text(story)
                                    .font(.system(size: 13.5, weight: .regular))
                                    .foregroundStyle(.white.opacity(0.92))
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                            )
                        } else if let onGenerateStory {
                            Button {
                                Haptics.tap()
                                onGenerateStory()
                            } label: {
                                HStack(spacing: 6) {
                                    if isGeneratingStory {
                                        ProgressView()
                                            .tint(.white)
                                            .scaleEffect(0.75)
                                    } else {
                                        Image(systemName: "text.quote")
                                            .font(.system(size: 12, weight: .medium))
                                    }
                                    Text(isGeneratingStory
                                         ? AppStrings.t("Merangkai cerita hari ini...", en: "Writing story...")
                                         : AppStrings.t("Tulis cerita foto ini", en: "Write photo story"))
                                        .font(.system(size: 12.5, weight: .medium))
                                }
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.white.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(GelatinousPressStyle(scale: 0.97))
                            .disabled(isGeneratingStory)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            if !caption.isEmpty {
                                Text(caption)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            if let subtitle, !subtitle.isEmpty {
                                Text(subtitle)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .background(
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.84)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
        }
        .preferredColorScheme(.dark)
        .confirmationDialog(
            AppStrings.t("Hapus foto ini?", en: "Delete this photo?"),
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(AppStrings.t("Hapus Foto", en: "Delete Photo"), role: .destructive) {
                onDelete?()
                dismiss()
            }
            Button(AppStrings.t("Batal", en: "Cancel"), role: .cancel) {}
        }
    }
}
