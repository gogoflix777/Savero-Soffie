import SwiftUI

// MARK: - 1. Apple Music-Grade Fluid Synced Lyrics + Reliable Inline Translation + Karaoke Slider + Genius + Tanya Mimo

struct LyricsMeaningSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let track: MusicTrack
    let accentColor: Color

    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }

    @State private var insights: SongInsightsResult?
    @State private var annotationByLineId: [Int: SongLyricAnnotation] = [:]
    @State private var isLoadingInsights = false
    @State private var showStoryExpanded = false
    @State private var selectedLineText: String?
    @State private var selectedAnnotation: SongLyricAnnotation?
    @State private var showOriginalGenius = false
    @State private var showAskMimo = false
    @State private var showSongNotes = false
    @State private var askMimoSeedLyric: String?
    @State private var userIsManualScrolling = false
    @State private var manualScrollResetTask: Task<Void, Never>?

    private var hdArtURL: URL? {
        music.currentHDArtworkURL ?? track.resolvedArtworkURL
    }

    private var songHasNotes: Bool {
        let vid = track.youtubeVideoId ?? track.id
        return !(store.musicSongNotesByVideo[vid] ?? []).isEmpty
    }

    /// Strips raw LRC metadata header lines like `"BirthdaySex(Up-Tempo|BonusTrack)-Jeremih"` at the top of lyrics.
    private static func sanitizedLyricLines(_ lines: [LyricLine], track: MusicTrack) -> [LyricLine] {
        guard let first = lines.first, lines.count > 1 else { return lines }
        let normLine = first.text.lowercased().filter { $0.isLetter || $0.isNumber }
        let normTitle = track.title.lowercased().filter { $0.isLetter || $0.isNumber }
        let normArtist = track.artist.lowercased().filter { $0.isLetter || $0.isNumber }
        let looksLikeRawHeader =
            (!normTitle.isEmpty && !normArtist.isEmpty && normLine.contains(normTitle) && normLine.contains(normArtist))
            || first.text.contains("|")
            || first.text.lowercased().contains("bonustrack")
            || first.text.lowercased().contains("up-tempo")
        return looksLikeRawHeader ? Array(lines.dropFirst()) : lines
    }

    var body: some View {
        VStack(spacing: 0) {
            // Drag indicator + Compact Song Header (Apple Music Lyrics style)
            VStack(spacing: 12) {
                Capsule()
                    .fill(.white.opacity(0.28))
                    .frame(width: 36, height: 4)
                    .padding(.top, 10)

                HStack(spacing: 10) {
                    Group {
                        if let u = hdArtURL {
                            CachedRemoteImage(url: u, maxPixelSize: 320) { img in
                                img.resizable().scaledToFill()
                            } placeholder: { Color.white.opacity(0.12) }
                        } else { Color.white.opacity(0.12) }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 4)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Text(track.artist)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                            if let badge = insights?.sourceBadge {
                                Text("· \(badge)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(accentColor)
                                    .lineLimit(1)
                            } else if isLoadingInsights {
                                ProgressView().controlSize(.mini).tint(.white.opacity(0.7))
                            }
                        }
                    }
                    .layoutPriority(1)

                    Spacer(minLength: 4)

                    // Clean 3-Control Header Cluster (Translate · More [Karaoke/Notes/Mimo] · Close — Zero 5-Button Squeeze!)
                    HStack(spacing: 8) {
                        if music.lyrics != nil {
                            Button {
                                Haptics.selection()
                                music.toggleLyricsTranslation()
                            } label: {
                                Group {
                                    if music.isTranslatingLyrics {
                                        ProgressView().controlSize(.mini).tint(music.showTranslatedLyrics ? .black : .white)
                                    } else {
                                        Image(systemName: "translate")
                                            .font(.footnote.weight(.semibold))
                                    }
                                }
                                .foregroundStyle(music.showTranslatedLyrics ? .black : .white.opacity(0.90))
                                .frame(width: 36, height: 36)
                                .background(music.showTranslatedLyrics ? Color.white : Color.white.opacity(0.12), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(AppStrings.t("Terjemahkan", en: "Translate"))
                        }

                        Menu {
                            Button {
                                Haptics.medium()
                                music.toggleKaraokeMode()
                            } label: {
                                Label(
                                    music.isKaraokeMode
                                        ? AppStrings.t("Matikan Karaoke", en: "Turn Off Karaoke")
                                        : AppStrings.t("Mode Karaoke", en: "Karaoke Mode"),
                                    systemImage: "music.mic"
                                )
                            }

                            Button {
                                Haptics.tap()
                                showSongNotes = true
                            } label: {
                                Label(AppStrings.t("Catatan Lagu", en: "Song Notes"), systemImage: "note.text")
                            }

                            Button {
                                Haptics.tap()
                                askMimoSeedLyric = selectedLineText
                                showAskMimo = true
                            } label: {
                                Label(AppStrings.t("Tanya Mimo soal Lirik", en: "Ask Mimo About Lyrics"), systemImage: "sparkles")
                            }
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "ellipsis")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle((music.isKaraokeMode || songHasNotes) ? accentColor : .white.opacity(0.90))
                                    .frame(width: 36, height: 36)
                                    .background(Color.white.opacity(0.12), in: Circle())
                                if music.isKaraokeMode || songHasNotes {
                                    Circle()
                                        .fill(accentColor)
                                        .frame(width: 6, height: 6)
                                        .offset(x: -2, y: 2)
                                }
                            }
                        }
                        .accessibilityLabel(AppStrings.t("Opsi lirik", en: "Lyrics options"))

                        Button {
                            Haptics.tap()
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.88))
                                .frame(width: 36, height: 36)
                                .background(Color.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(AppStrings.t("Tutup", en: "Close"))
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 8)

                // Collapsible Genius "Tentang Lagu Ini" Glass Card
                if let ins = insights, let story = ins.storySummary, !story.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            withAnimation(.easeOut(duration: 0.22)) { showStoryExpanded.toggle() }
                        } label: {
                            HStack {
                                Text(ins.hasGeniusData == true
                                     ? AppStrings.t("Tentang Lagu · Genius", en: "About · Genius")
                                     : AppStrings.t("Tentang Lagu Ini", en: "About This Song"))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(accentColor)
                                Spacer()
                                if let yr = ins.releaseDate, !yr.isEmpty {
                                    Text(yr)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.white.opacity(0.60))
                                }
                                Image(systemName: showStoryExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.60))
                            }
                        }
                        .buttonStyle(.plain)

                        Text(Self.cleanInlineMarkdown(story))
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .foregroundStyle(.white.opacity(0.86))
                            .lineLimit(showStoryExpanded ? nil : 2)

                        if showStoryExpanded {
                            VStack(alignment: .leading, spacing: 3) {
                                if let writers = ins.writers, !writers.isEmpty {
                                    Text("\(AppStrings.t("Penulis", en: "Writers")): \(writers)")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.62))
                                }
                                if let producers = ins.producers, !producers.isEmpty {
                                    Text("\(AppStrings.t("Produser", en: "Producers")): \(producers)")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.62))
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(14)
                    .background(.ultraThinMaterial.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.6))
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
                }

                // Zero-Overlap Apple Music Synced Lyrics Canvas (Constant Line Height + Clean Leading Metadata Strip)
                if music.isLoadingLyrics {
                    Spacer()
                    ProgressView().tint(.white)
                    Spacer()
                } else if let lyr = music.lyrics, !lyr.lines.isEmpty {
                    let activeIdx = lyr.isSynced ? lyr.activeLineIndex(atSeconds: music.currentTimeSeconds) : nil
                    let displayLines = Self.sanitizedLyricLines(lyr.lines, track: track)
                    ScrollViewReader { proxy in
                        ZStack(alignment: .bottomTrailing) {
                            ScrollView(showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 20) {
                                    ForEach(displayLines) { line in
                                        let isSyncedMode = lyr.isSynced && activeIdx != nil
                                        let isActive = (activeIdx == line.id)
                                        let isPast = activeIdx.map { line.id < $0 } ?? false
                                        let distance = activeIdx.map { abs($0 - line.id) } ?? 0
                                        let matchedAnn = annotationByLineId[line.id]
                                        let isSelected = selectedLineText == line.text

                                        let primaryOpacity: Double = {
                                            if !isSyncedMode { return 0.90 }
                                            if isActive { return 1.0 }
                                            if isPast { return 0.28 }
                                            if distance == 1 { return 0.50 }
                                            return 0.32
                                        }()

                                        HStack(alignment: .top, spacing: 10) {
                                            if matchedAnn != nil {
                                                RoundedRectangle(cornerRadius: 2)
                                                    .fill(accentColor.opacity(isSelected || isActive ? 0.95 : 0.42))
                                                    .frame(width: 2.5)
                                                    .padding(.vertical, 4)
                                            }

                                            VStack(alignment: .leading, spacing: 4) {
                                                if isActive && line.isWordSynced {
                                                    LiveWordSyncedLyricText(line: line)
                                                } else {
                                                    Text(line.text)
                                                        .font(.system(size: 22, weight: isActive ? .bold : .semibold))
                                                        .lineSpacing(4)
                                                        .foregroundStyle(Color.white.opacity(primaryOpacity))
                                                }

                                                if music.showTranslatedLyrics, let tr = line.translatedText, !tr.isEmpty {
                                                    Text(tr)
                                                        .font(.footnote)
                                                        .lineSpacing(2)
                                                        .foregroundStyle(Color.white.opacity(isActive ? 0.80 : (isSyncedMode ? 0.38 : 0.62)))
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .animation(.easeOut(duration: 0.22), value: isActive)
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            Haptics.selection()
                                            if let ann = matchedAnn {
                                                withAnimation(.easeOut(duration: 0.22)) {
                                                    selectedLineText = line.text
                                                    selectedAnnotation = ann
                                                    showOriginalGenius = false
                                                }
                                            } else {
                                                if lyr.isSynced {
                                                    userIsManualScrolling = false
                                                    music.seek(to: line.timeMs / 1000.0)
                                                }
                                                withAnimation(.easeOut(duration: 0.22)) {
                                                    selectedLineText = line.text
                                                    selectedAnnotation = nil
                                                }
                                            }
                                        }
                                        .id(line.id)
                                    }
                                }
                                .padding(.horizontal, 24)
                                .padding(.top, 20)
                                .padding(.bottom, 140)
                            }
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 12)
                                    .onChanged { _ in
                                        if !userIsManualScrolling {
                                            userIsManualScrolling = true
                                        }
                                        manualScrollResetTask?.cancel()
                                        manualScrollResetTask = Task {
                                            try? await Task.sleep(for: .seconds(8))
                                            guard !Task.isCancelled else { return }
                                            await MainActor.run {
                                                userIsManualScrolling = false
                                            }
                                        }
                                    }
                            )
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.0),
                                        .init(color: .black, location: 0.04),
                                        .init(color: .black, location: 0.90),
                                        .init(color: .clear, location: 1.0),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .onChange(of: activeIdx) { _, nextIdx in
                                if let nextIdx, selectedLineText == nil, !userIsManualScrolling {
                                    withAnimation(.easeOut(duration: 0.42)) {
                                        proxy.scrollTo(nextIdx, anchor: UnitPoint(x: 0.5, y: 0.34))
                                    }
                                }
                            }

                            if userIsManualScrolling, let activeIdx {
                                Button {
                                    Haptics.tap()
                                    userIsManualScrolling = false
                                    manualScrollResetTask?.cancel()
                                    withAnimation(.easeOut(duration: 0.35)) {
                                        proxy.scrollTo(activeIdx, anchor: UnitPoint(x: 0.5, y: 0.34))
                                    }
                                } label: {
                                    Image(systemName: "arrow.up.and.down.text.horizontal")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(.black)
                                        .frame(width: 38, height: 38)
                                        .background(Color.white.opacity(0.92), in: Circle())
                                        .shadow(color: .black.opacity(0.28), radius: 8, y: 4)
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 20)
                                .padding(.bottom, 16)
                                .transition(.opacity.combined(with: .scale(scale: 0.88)))
                            }
                        }
                    }
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            if let anns = insights?.annotations, !anns.isEmpty {
                                Text("Breakdown Lirik (\(insights?.sourceBadge ?? "Genius"))")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.80))
                                ForEach(anns) { ann in
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("“\(ann.fragment)”")
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundStyle(accentColor)
                                        Text(Self.cleanInlineMarkdown(ann.explanationId))
                                            .font(.system(size: 13.5))
                                            .foregroundStyle(.white.opacity(0.90))
                                    }
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                            } else {
                                Text("Lirik belum tersedia untuk lagu ini. Ketuk tombol Mimo di atas untuk membahas maknanya.")
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(.white.opacity(0.68))
                                    .padding(.top, 44)
                            }
                        }
                        .padding(22)
                    }
                }

                // Inline Apple Music Sing Karaoke Vocal Volume Slider (appears cleanly when Karaoke is ON!)
                if music.isKaraokeMode {
                    karaokeVocalSliderBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Per-Lyric Genius Annotation Inspection Card
                if let tappedLine = selectedLineText {
                    lyricInspectionCard(lineText: tappedLine, annotation: selectedAnnotation)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { fluidAuraBackdrop }
        .clipped()
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .sheet(isPresented: $showAskMimo) {
            AskMimoMusicSheetView(
                track: track,
                selectedLyric: askMimoSeedLyric,
                insights: insights,
                lyricsLines: music.lyrics?.lines.map(\.text) ?? [],
                accentColor: accentColor
            )
            .environment(store)
            .applyAppTheme()
        }
        .sheet(isPresented: $showSongNotes) {
            LiveSongChatSheetView(track: track, accentColor: accentColor)
                .environment(store)
                .applyAppTheme()
        }
        .task(id: track.id) {
            await loadInsights()
        }
        .onChange(of: music.lyrics?.lines.count) { _, _ in
            rebuildAnnotationIndex()
        }
        .onDisappear {
            manualScrollResetTask?.cancel()
        }
    }

    private var fluidAuraBackdrop: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.06, green: 0.06, blue: 0.08)
                if let preBlurred = music.cachedSoftBackdropImage {
                    Image(uiImage: preBlurred)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .opacity(0.46)
                }
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.32),
                        Color.black.opacity(0.50),
                        Color.black.opacity(0.80),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private static func cleanInlineMarkdown(_ raw: String) -> AttributedString {
        if let parsed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return parsed
        }
        let stripped = raw
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "`", with: "")
        return AttributedString(stripped)
    }

    private struct LiveWordSyncedLyricText: View {
        let line: LyricLine
        private var music: MusicPlayerEngine { MusicPlayerEngine.shared }

        var body: some View {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !music.isPlaying)) { _ in
                let liveMs = music.livePlaybackSeconds() * 1000.0 + 40.0
                Text(Self.attributedLine(for: line, currentMs: liveMs))
                    .font(.system(size: 22, weight: .bold))
                    .lineSpacing(4)
            }
        }

        private static func attributedLine(for line: LyricLine, currentMs: Double) -> AttributedString {
            var composed = AttributedString()
            let count = line.words.count
            for (idx, word) in line.words.enumerated() {
                let suffix = (idx < count - 1 && word.trailingSpace) ? " " : ""
                var part = AttributedString(word.text + suffix)
                let dur = max(55.0, word.endMs - word.startMs)
                let progress = min(1.0, max(0.0, (currentMs - word.startMs) / dur))
                // Crisp Apple Music-style illumination: unsung dim (0.34) -> active/sung full bright (1.0)
                let alpha = 0.34 + 0.66 * progress
                part.foregroundColor = Color.white.opacity(alpha)
                composed.append(part)
            }
            return composed
        }
    }

    private var karaokeVocalSliderBar: some View {
        VStack(spacing: 7) {
            if music.isPreparingKaraoke {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(accentColor)
                    Text(music.karaokeStatusText ?? "Menyiapkan AI Karaoke...")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(Int(round(music.karaokeProgress * 100)))%")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(accentColor)
                }
                ProgressView(value: min(1.0, max(0.02, music.karaokeProgress)))
                    .tint(accentColor)
            } else {
                HStack(spacing: 12) {
                    Button {
                        Haptics.tap()
                        music.setKaraokeVocalVolume(0.0)
                    } label: {
                        Image(systemName: "mic.slash.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(music.karaokeVocalVolume <= 0.02 ? accentColor : .white.opacity(0.75))
                    }
                    .buttonStyle(.plain)

                    Slider(
                        value: Binding(
                            get: { Double(music.karaokeVocalVolume) },
                            set: { music.setKaraokeVocalVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .tint(accentColor)

                    Button {
                        Haptics.tap()
                        music.setKaraokeVocalVolume(music.karaokeVocalVolume > 0.5 ? 0.15 : 1.0)
                    } label: {
                        Image(systemName: "music.mic")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                    }
                    .buttonStyle(.plain)

                    Text("\(Int(round(music.karaokeVocalVolume * 100)))%")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.82))
                        .frame(width: 36, alignment: .trailing)
                }

                if let status = music.karaokeStatusText {
                    HStack(spacing: 5) {
                        Image(systemName: music.karaokeUsedAI ? "sparkles" : "waveform")
                            .font(.system(size: 10, weight: .bold))
                        Text(status)
                            .font(.system(size: 10.5, weight: .semibold))
                        Spacer()
                        Text(music.karaokeVocalVolume <= 0.02 ? "Instrumental Murni" : "Vokal \(Int(round(music.karaokeVocalVolume * 100)))%")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.70))
                    }
                    .foregroundStyle(accentColor)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 0.7))
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func lyricInspectionCard(lineText: String, annotation: SongLyricAnnotation?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(annotation?.source == "Genius" ? "Anotasi Genius" : (annotation != nil ? "Makna Lirik" : "Baris Dipilih"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(accentColor)
                        if annotation?.verified == true {
                            Text("· Verified Artist")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    Text("“\(lineText)”")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                Spacer()
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        selectedLineText = nil
                        selectedAnnotation = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
            }

            if let ann = annotation {
                Text(Self.cleanInlineMarkdown(showOriginalGenius ? (ann.geniusOriginal ?? ann.explanationId) : ann.explanationId))
                    .font(.system(size: 13.5))
                    .lineSpacing(3)
                    .foregroundStyle(.white.opacity(0.90))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Belum ada anotasi Genius khusus untuk baris ini. Ketuk tombol di bawah untuk tanya Mimo.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.72))
            }

            HStack(spacing: 10) {
                Button {
                    Haptics.tap()
                    askMimoSeedLyric = lineText
                    showAskMimo = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bubble.left.and.text.bubble.right")
                            .font(.system(size: 12, weight: .semibold))
                        Text("Tanya Mimo soal baris ini")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(accentColor, in: Capsule())
                }
                .buttonStyle(GelatinousPressStyle(scale: 0.95))

                if let orig = annotation?.geniusOriginal, !orig.isEmpty {
                    Button {
                        showOriginalGenius.toggle()
                    } label: {
                        Text(showOriginalGenius ? "Indonesia" : "Genius Asli")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.80))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 0.7))
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private func loadInsights() async {
        if let hit = await MusicInsightsService.shared.cached(for: track),
           (hit.storySummary != nil || !hit.annotations.isEmpty) {
            insights = hit
            rebuildAnnotationIndex()
            return
        }
        isLoadingInsights = true
        defer { isLoadingInsights = false }
        let lines = music.lyrics?.lines.map(\.text) ?? []
        insights = try? await MusicInsightsService.shared.fetchInsights(for: track, lyricsLines: lines)
        rebuildAnnotationIndex()
    }

    private func rebuildAnnotationIndex() {
        guard let ins = insights, let lines = music.lyrics?.lines else {
            annotationByLineId = [:]
            return
        }
        var map: [Int: SongLyricAnnotation] = [:]
        for line in lines {
            if let ann = ins.annotation(matchingLyricLine: line.text) {
                map[line.id] = ann
            }
        }
        annotationByLineId = map
    }
}

// MARK: - 2. Ask Mimo Music Q&A Sheet (Mimo Directly Reads Genius Annotations + Song Story + Lyrics!)

struct AskMimoMusicSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let track: MusicTrack
    let selectedLyric: String?
    let insights: SongInsightsResult?
    let lyricsLines: [String]
    let accentColor: Color

    @State private var turns: [MimoSongChatTurn] = []
    @State private var draft = ""
    @State private var isSending = false
    @State private var loadedInsights: SongInsightsResult?

    private var activeInsights: SongInsightsResult? { loadedInsights ?? insights }

    private var quickSuggestions: [String] {
        if let selectedLyric, !selectedLyric.isEmpty {
            return [
                "Apa makna mendalam dari baris \"\(selectedLyric)\"?",
                "Menurut Genius, ada cerita tersembunyi di lagu ini?",
                "Kesan lagu ini buat kita berdua apa ya?"
            ]
        }
        return [
            "Ceritain makna & latar belakang lagu ini dong",
            "Bagian lirik mana yang paling penting menurut Genius?",
            "Fakta menarik soal pencipta & produksi lagu ini"
        ]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Group {
                        if let u = MusicPlayerEngine.shared.currentHDArtworkURL ?? track.resolvedArtworkURL {
                            CachedRemoteImage(url: u, maxPixelSize: 160) { img in
                                img.resizable().scaledToFill()
                            } placeholder: { Color.white.opacity(0.1) }
                        } else { Color.white.opacity(0.1) }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Text(track.artist)
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.65))
                                .lineLimit(1)
                            if activeInsights?.hasGeniusData == true {
                                Text("· Genius tersambung")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(accentColor)
                            }
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.05))

                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 14) {
                            if let selectedLyric, !selectedLyric.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Fokus lirik")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.55))
                                    Text("“\(selectedLyric)”")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(accentColor)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }

                            if turns.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 12) {
                                        MimoBlobView(mode: .idle, size: 44)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Tanya Mimo")
                                                .font(.system(size: 14.5, weight: .semibold))
                                                .foregroundStyle(.white)
                                            Text("Makna singkat dari Genius & Web")
                                                .font(.system(size: 12))
                                                .foregroundStyle(.white.opacity(0.58))
                                        }
                                    }
                                    .padding(.bottom, 4)

                                    ForEach(quickSuggestions, id: \.self) { q in
                                        Button {
                                            Haptics.tap()
                                            Task { await sendQuestion(q) }
                                        } label: {
                                            Text(q)
                                                .font(.system(size: 13.5, weight: .medium))
                                                .foregroundStyle(.white.opacity(0.90))
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 11)
                                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.top, 4)
                            }

                            ForEach(turns) { turn in
                                let isUser = turn.role == "user"
                                VStack(alignment: isUser ? .trailing : .leading, spacing: 5) {
                                    if !isUser {
                                        HStack(spacing: 6) {
                                            MimoGlyphIcon(size: 14, bodyColor: accentColor, eyeColor: .black)
                                            Text("Mimo")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(accentColor)
                                            let sourceNote: String? = {
                                                if turn.usedGeniusContext && turn.usedWebSearch { return "Genius · Web" }
                                                if turn.usedWebSearch { return "Web" }
                                                if turn.usedGeniusContext { return "Genius" }
                                                return nil
                                            }()
                                            if let sourceNote {
                                                Text("· \(sourceNote)")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.white.opacity(0.48))
                                            }
                                        }
                                    }
                                    if isUser {
                                        Text(turn.text)
                                            .font(.system(size: 14.5))
                                            .lineSpacing(3)
                                            .foregroundStyle(.black)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 10)
                                            .background(accentColor, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    } else {
                                        MimoFormattedReplyView(rawText: turn.text, accentColor: accentColor)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 12)
                                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 0.6))
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
                                .id(turn.id)
                            }

                            if isSending {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small).tint(.white)
                                    Text("Mimo sedang membaca lirik & catatan Genius...")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.white.opacity(0.60))
                                }
                                .padding(.top, 4)
                            }
                        }
                        .padding(18)
                    }
                    .onChange(of: turns.count) { _, _ in
                        if let last = turns.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                HStack(spacing: 10) {
                    TextField("Tanya Mimo...", text: $draft, axis: .vertical)
                        .lineLimit(1...3)
                        .font(.system(size: 14.5))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    Button {
                        let q = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !q.isEmpty else { return }
                        draft = ""
                        Task { await sendQuestion(q) }
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 38, height: 38)
                            .background(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.white.opacity(0.25) : accentColor, in: Circle())
                    }
                    .disabled(isSending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(red: 0.08, green: 0.08, blue: 0.10))
            }
            .background(Color(red: 0.06, green: 0.06, blue: 0.08).ignoresSafeArea())
            .navigationTitle("Tanya Mimo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .foregroundStyle(.white)
                }
            }
            .task {
                if insights == nil {
                    loadedInsights = try? await MusicInsightsService.shared.fetchInsights(for: track, lyricsLines: lyricsLines)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    private func sendQuestion(_ text: String) async {
        let userTurn = MimoSongChatTurn(role: "user", text: text, usedGeniusContext: false)
        turns.append(userTurn)
        isSending = true
        defer { isSending = false }
        do {
            let res = try await MusicInsightsService.shared.askMimoAboutSong(
                track: track,
                senderProfile: store.activeProfile,
                question: text,
                selectedLyric: selectedLyric,
                insights: activeInsights,
                lyricsLines: lyricsLines,
                history: turns.dropLast()
            )
            if let reply = res.reply, !reply.isEmpty {
                turns.append(MimoSongChatTurn(
                    role: "mimo",
                    text: reply,
                    usedGeniusContext: res.usedGeniusContext ?? false,
                    usedWebSearch: res.usedWebSearch ?? false
                ))
            }
        } catch {
            turns.append(MimoSongChatTurn(
                role: "mimo",
                text: "Maaf, aku belum bisa terhubung sekarang (\(error.localizedDescription)).",
                usedGeniusContext: false
            ))
        }
    }
}

// MARK: - 2B. Clean Rich Formatted Mimo Reply Renderer (ZERO Raw * / ** / # Markdown Clutter!)

struct MimoFormattedReplyView: View {
    let rawText: String
    let accentColor: Color

    private enum Block: Identifiable {
        case heading(id: Int, text: String)
        case bullet(id: Int, lead: String?, body: String)
        case paragraph(id: Int, text: String)

        var id: Int {
            switch self {
            case .heading(let id, _): return id
            case .bullet(let id, _, _): return id
            case .paragraph(let id, _): return id
            }
        }
    }

    private var blocks: [Block] {
        let lines = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines)
        var out: [Block] = []
        var nextId = 0

        func stripMarkdown(_ s: String) -> String {
            s.replacingOccurrences(of: "**", with: "")
                .replacingOccurrences(of: "__", with: "")
                .replacingOccurrences(of: "`", with: "")
                .replacingOccurrences(of: "*", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            // Markdown heading (# ... or standalone **Heading:**)
            if trimmed.hasPrefix("#") {
                let clean = stripMarkdown(trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))
                if !clean.isEmpty {
                    out.append(.heading(id: nextId, text: clean))
                    nextId += 1
                }
                continue
            }

            // Bullet point (• , - , * , 1. )
            let isBullet = trimmed.hasPrefix("•") || trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ")
            if isBullet {
                let rest = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                let clean = stripMarkdown(rest)
                // Split "Title — explanation" or "Title: explanation" into bold lead + body
                if let sepRange = clean.range(of: " — ") ?? clean.range(of: " - ") ?? clean.range(of: ": ") {
                    let lead = String(clean[..<sepRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let body = String(clean[sepRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !lead.isEmpty && lead.count <= 42 && !body.isEmpty {
                        out.append(.bullet(id: nextId, lead: lead, body: body))
                        nextId += 1
                        continue
                    }
                }
                out.append(.bullet(id: nextId, lead: nil, body: clean))
                nextId += 1
                continue
            }

            let clean = stripMarkdown(trimmed)
            if !clean.isEmpty {
                out.append(.paragraph(id: nextId, text: clean))
                nextId += 1
            }
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let text):
                    Text(text)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(accentColor)
                case .bullet(_, let lead, let body):
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(accentColor.opacity(0.85))
                            .frame(width: 5, height: 5)
                            .padding(.top, 7)
                        Group {
                            if let lead {
                                Text(lead).fontWeight(.semibold).foregroundStyle(.white)
                                + Text(" — ").foregroundStyle(.white.opacity(0.45))
                                + Text(body).foregroundStyle(.white.opacity(0.88))
                            } else {
                                Text(body).foregroundStyle(.white.opacity(0.90))
                            }
                        }
                        .font(.system(size: 14))
                        .lineSpacing(3)
                    }
                case .paragraph(_, let text):
                    Text(text)
                        .font(.system(size: 14.5))
                        .lineSpacing(3.5)
                        .foregroundStyle(.white.opacity(0.92))
                }
            }
        }
    }
}

// MARK: - 3. Live Song Chat & Couple Song Memories (Inspired by Gambar 1 "Music Squad" Live Chat!)

struct LiveSongChatSheetView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let track: MusicTrack
    let accentColor: Color

    @State private var draft = ""
    @State private var isSending = false

    private var vid: String { track.youtubeVideoId ?? track.id }
    private var notes: [MusicSongNoteRow] { store.musicSongNotesByVideo[vid] ?? [] }
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = theme.palette
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Group {
                        if let u = MusicPlayerEngine.shared.currentHDArtworkURL ?? track.resolvedArtworkURL {
                            CachedRemoteImage(url: u, maxPixelSize: 200) { img in
                                img.resizable().scaledToFill()
                            } placeholder: { theme.surface2 }
                        } else { theme.surface2 }
                    }
                    .frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("Savero & \(store.partnerDisplayName)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.accent)
                            if MusicPlayerEngine.shared.isJamActive {
                                Circle().fill(Color.green).frame(width: 6, height: 6)
                                Text("Live")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(theme.secondaryInk)
                            }
                        }
                        Text(track.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: 12.5))
                            .foregroundStyle(theme.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(16)
                .background(theme.surface)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.separator.opacity(0.5)).frame(height: 0.6)
                }

                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        if notes.isEmpty {
                            VStack(spacing: 8) {
                                Text("Belum ada catatan di lagu ini")
                                    .font(.system(size: 14.5, weight: .medium))
                                    .foregroundStyle(theme.secondaryInk)
                                Text("Tulis kesan atau momen kalian saat dengar lagu ini. Catatan tersimpan dan muncul lagi setiap lagu ini diputar.")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(theme.mutedInk)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.horizontal, 28)
                            .padding(.top, 56)
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(notes) { note in
                                    let isMine = note.authorProfile == store.activeProfile.rawValue
                                    HStack(alignment: .top, spacing: 10) {
                                        if !isMine {
                                            Circle()
                                                .fill(theme.surface2)
                                                .frame(width: 30, height: 30)
                                                .overlay(
                                                    Text(String(note.authorProfile.prefix(1)))
                                                        .font(.system(size: 12.5, weight: .semibold))
                                                        .foregroundStyle(theme.ink)
                                                )
                                        }
                                        VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
                                            Text(note.authorProfile)
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(theme.mutedInk)
                                            Text(note.body)
                                                .font(.system(size: 14))
                                                .foregroundStyle(isMine ? theme.accentInk : theme.ink)
                                                .padding(.horizontal, 13)
                                                .padding(.vertical, 9)
                                                .background(
                                                    isMine ? theme.accent : theme.surface,
                                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                )
                                        }
                                        .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
                                    }
                                    .id(note.id)
                                }
                            }
                            .padding(16)
                        }
                    }
                    .onChange(of: notes.count) { _, _ in
                        if let last = notes.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                HStack(spacing: 10) {
                    TextField("Tulis pesan di lagu ini...", text: $draft, axis: .vertical)
                        .lineLimit(1...3)
                        .font(.system(size: 14.5))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.separator.opacity(0.6), lineWidth: 0.6))

                    Button {
                        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !body.isEmpty else { return }
                        draft = ""
                        Task {
                            isSending = true
                            await store.sendSongNote(track: track, body: body)
                            isSending = false
                        }
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.accentInk)
                            .frame(width: 38, height: 38)
                            .background(theme.accent, in: Circle())
                    }
                    .disabled(isSending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(theme.canvas)
            }
            .background(theme.canvas.ignoresSafeArea())
            .navigationTitle("Obrolan Lagu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .foregroundStyle(theme.accent)
                }
            }
            .task(id: vid) {
                await store.loadSongNotes(for: vid)
            }
        }
        .presentationDetents([.medium, .large])
        .applyAppTheme()
    }
}
