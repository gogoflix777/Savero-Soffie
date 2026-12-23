import SwiftUI

// MARK: - Audio Studio Sheet (Forced Dolby Spatial 3D + AutoMix BPM + Quality Selector + 10-Band Parametric EQ + Live Telemetry)

struct AudioStudioSheetView: View {
    @Environment(\.dismiss) private var dismiss
    private var music: MusicPlayerEngine { MusicPlayerEngine.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Live Audio Pipeline Telemetry Card (Real iOS AVAudioSession & Engine figures!)
                    livePipelineCard

                    // 2. Forced Dolby / Spatial 3D Audio DSP Card
                    dolbySpatialCard

                    // 3. AutoMix (Apple Music / ReChord BPM Matching + Bass Swap)
                    autoMixCard

                    // 4. Streaming & Cache Quality Selector
                    qualitySelectorCard

                    // 5. 10-Band Parametric Equalizer + Presets
                    equalizerCard
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .background(SemanticPalette.mediaDarkBackdrop.ignoresSafeArea())
            .navigationTitle("Audio Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(AppStrings.done) { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .onAppear {
                music.refreshAudioTelemetry()
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    // MARK: - 1. Live Audio Pipeline Telemetry

    private var livePipelineCard: some View {
        let tel = music.telemetry
        let streamLabel = music.activeStreamInfo?.qualityLabel ?? music.audioQuality.label
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(tel.isEngineDSPActive ? Color(red: 0.25, green: 0.90, blue: 0.56) : Color(red: 0.98, green: 0.78, blue: 0.30))
                        .frame(width: 8, height: 8)
                    Text(tel.isEngineDSPActive ? "Dual-Deck DSP Aktif" : "Native HLS Streaming")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                }
                Spacer()
                Text(tel.routeName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                telemetryChip(title: "Kualitas", value: streamLabel)
                telemetryChip(title: "Output", value: "\(tel.formattedSampleRate) · \(tel.outputChannels)ch")
                if let bpm = tel.activeBpm {
                    telemetryChip(title: "Tempo", value: "\(Int(round(bpm))) BPM")
                }
            }

            if tel.isAutoMixing, let status = tel.autoMixStatusLabel {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ThemeEngine.shared.accent)
                    Text(status)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ThemeEngine.shared.accent)
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.11), lineWidth: 0.8))
    }

    private func telemetryChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(.white.opacity(0.45))
            Text(value)
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    // MARK: - 2. Forced Dolby / Spatial 3D DSP

    private var dolbySpatialCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform.badge.magnifyingglass")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(SemanticPalette.warningBright)
                        Text("Forced Dolby · Spatial 3D")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text(AppStrings.t("Mid/Side Stereo Widener + Binaural Crossfeed + Soft Peak Limiter ala ReChord (aktif di speaker iPhone, earphone, & TWS).", en: "ReChord-grade Mid/Side Stereo Widener + Binaural Crossfeed + Limiter across speakers, wired & Bluetooth."))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.62))
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(
                    get: { music.forcedDolbySpatial },
                    set: { val in
                        Haptics.selection()
                        music.setForcedDolbySpatial(val)
                    }
                ))
                .labelsHidden()
                .tint(ThemeEngine.shared.accent)
            }

            if music.forcedDolbySpatial {
                HStack(spacing: 8) {
                    ForEach(SpatialDolbyStrength.allCases) { st in
                        let sel = music.spatialStrength == st
                        Button {
                            Haptics.selection()
                            withAnimation(GraviMotion.ui) {
                                music.setSpatialStrength(st)
                            }
                        } label: {
                            Text(st.label)
                                .font(.system(size: 12.5, weight: sel ? .bold : .medium))
                                .foregroundStyle(sel ? .black : .white.opacity(0.84))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(sel ? Color.white : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.11), lineWidth: 0.8))
    }

    // MARK: - 3. AutoMix (BPM Matching + DJ Bass Swap)

    private var autoMixCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "infinity")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ThemeEngine.shared.accent)
                Text("AutoMix · Transisi Seamless")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                if let nextBpm = music.telemetry.nextBpm {
                    Text("Next: \(Int(round(nextBpm))) BPM")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                        .foregroundStyle(SemanticPalette.success)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(SemanticPalette.success.opacity(0.16), in: Capsule())
                }
            }

            HStack(spacing: 6) {
                ForEach(AutoMixMode.allCases) { mode in
                    let sel = music.autoMixMode == mode
                    Button {
                        Haptics.selection()
                        withAnimation(GraviMotion.ui) {
                            music.setAutoMixMode(mode)
                        }
                    } label: {
                        Text(mode.label)
                            .font(.system(size: 12.5, weight: sel ? .bold : .medium))
                            .foregroundStyle(sel ? .black : .white.opacity(0.82))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(sel ? Color.white : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(music.autoMixMode.detail)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.62))

            if music.autoMixMode != .off {
                VStack(spacing: 4) {
                    HStack {
                        Text(AppStrings.t("Durasi Transisi", en: "Transition Length"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.76))
                        Spacer()
                        Text("\(Int(round(music.autoMixDurationSeconds))) detik")
                            .font(.system(size: 12, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    Slider(
                        value: Binding(
                            get: { music.autoMixDurationSeconds },
                            set: { music.setAutoMixDuration($0) }
                        ),
                        in: 5...14,
                        step: 1
                    )
                    .tint(ThemeEngine.shared.accent)
                }
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.11), lineWidth: 0.8))
    }

    // MARK: - 4. Streaming & Cache Quality Selector

    private var qualitySelectorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "hifispeaker.fill")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
                Text(AppStrings.t("Kualitas Streaming", en: "Streaming Quality"))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
            }

            ForEach(AudioQualityPreference.allCases) { q in
                let sel = music.audioQuality == q
                Button {
                    Haptics.selection()
                    withAnimation(GraviMotion.ui) {
                        music.setAudioQuality(q)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(sel ? SemanticPalette.success : .white.opacity(0.35))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(q.label)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(q.detail)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.58))
                        }
                        Spacer()
                    }
                    .padding(11)
                    .background(Color.white.opacity(sel ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.11), lineWidth: 0.8))
    }

    // MARK: - 5. 10-Band Parametric Equalizer

    private var equalizerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "slider.vertical.3")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white.opacity(0.88))
                Text("Equalizer 10-Band")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button(AppStrings.t("Reset", en: "Reset")) {
                    Haptics.tap()
                    music.selectEqualizerPreset(.flat)
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.68))
            }

            // Preset Pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(EqualizerPreset.selectablePresets) { preset in
                        let sel = music.eqPreset == preset
                        Button {
                            Haptics.selection()
                            withAnimation(GraviMotion.ui) {
                                music.selectEqualizerPreset(preset)
                            }
                        } label: {
                            Text(preset.label)
                                .font(.system(size: 12, weight: sel ? .bold : .medium))
                                .foregroundStyle(sel ? .black : .white.opacity(0.82))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6.5)
                                .background(sel ? Color.white : Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 10 Interactive Vertical EQ Sliders (32 Hz -> 16 kHz)
            HStack(spacing: 4) {
                ForEach(0..<10, id: \.self) { idx in
                    let db = music.eqBandsDb.indices.contains(idx) ? music.eqBandsDb[idx] : 0
                    eqBandColumn(
                        label: EqualizerPreset.bandLabels[idx],
                        valueDb: db,
                        onChange: { newDb in
                            music.updateEqualizerBand(index: idx, gainDb: newDb)
                        }
                    )
                }
            }
            .frame(height: 152)
            .padding(.top, 4)
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.11), lineWidth: 0.8))
    }

    private func eqBandColumn(label: String, valueDb: Float, onChange: @escaping (Float) -> Void) -> some View {
        VStack(spacing: 5) {
            Text(String(format: "%+.0f", valueDb))
                .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                .foregroundStyle(abs(valueDb) > 0.4 ? Color.white : Color.white.opacity(0.45))

            GeometryReader { geo in
                let h = max(1, geo.size.height)
                let norm = CGFloat((valueDb + 9.0) / 18.0) // 0 = -9dB, 0.5 = 0dB, 1 = +9dB
                let thumbY = h * (1.0 - norm)
                let midY = h * 0.5

                ZStack(alignment: .top) {
                    // Track rail
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .frame(width: 4, height: h)
                        .position(x: geo.size.width / 2, y: midY)

                    // Active fill from center 0dB to thumb
                    let fillTop = min(midY, thumbY)
                    let fillH = max(2, abs(thumbY - midY))
                    Capsule()
                        .fill(valueDb >= 0 ? ThemeEngine.shared.accent : Color(red: 0.45, green: 0.72, blue: 1.0))
                        .frame(width: 4, height: fillH)
                        .position(x: geo.size.width / 2, y: fillTop + fillH / 2)

                    // Draggable thumb knob
                    Circle()
                        .fill(Color.white)
                        .frame(width: 14, height: 14)
                        .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                        .position(x: geo.size.width / 2, y: min(h - 7, max(7, thumbY)))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let clampedY = min(h, max(0, val.location.y))
                            let n = 1.0 - Float(clampedY / h)
                            let newDb = (n * 18.0 - 9.0).rounded()
                            onChange(newDb)
                        }
                )
            }

            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.58))
        }
        .frame(maxWidth: .infinity)
    }
}
