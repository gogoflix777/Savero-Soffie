import SwiftUI

// MARK: - Login View

struct LoginView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        let _ = ThemeEngine.shared.palette
        ScrollView {
            VStack(spacing: 22) {
                Spacer(minLength: 40)

                BundledImage("logo-couple-3d")
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .padding(14)
                    .liquidGlassCard(cornerRadius: 30, tint: theme.accent.opacity(0.18))

                VStack(spacing: 6) {
                    Text(AppStrings.t("Masuk ke Ruang Kita", en: "Sign In to Our Space"))
                        .font(AppType.screenTitle)
                        .tracking(-0.3)
                        .foregroundStyle(theme.ink)
                    Text(AppStrings.t("Ruang privat Savero & Soffie di Semarang.", en: "Private couple space for Savero & Soffie."))
                        .font(.subheadline)
                        .foregroundStyle(theme.secondaryInk)
                        .multilineTextAlignment(.center)
                }

                VStack(spacing: 14) {
                    Button {
                        Task {
                            isSubmitting = true
                            await store.signInWithGoogle()
                            isSubmitting = false
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "globe")
                                .font(.body.weight(.semibold))
                            Text(isSubmitting ? "Menghubungkan…" : "Masuk dengan Google")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    }
                    .liquidSecondaryButton()
                    .disabled(isSubmitting)

                    HStack {
                        Rectangle().fill(.secondary.opacity(0.25)).frame(height: 1)
                        Text("atau email")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Rectangle().fill(.secondary.opacity(0.25)).frame(height: 1)
                    }

                    VStack(spacing: 12) {
                        HStack(spacing: 10) {
                            Image(systemName: "envelope.fill")
                                .foregroundStyle(theme.accent)
                            TextField("nama@email.com", text: $email)
                                .textContentType(.emailAddress)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(14)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.7))

                        HStack(spacing: 10) {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(theme.accent)
                            SecureField("Kata sandi", text: $password)
                                .textContentType(.password)
                        }
                        .padding(14)
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.separator, lineWidth: 0.7))
                    }

                    if let error = store.authError {
                        Text(error)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SemanticPalette.destructive)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        Task {
                            isSubmitting = true
                            await store.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
                            isSubmitting = false
                        }
                    } label: {
                        Text(isSubmitting ? "Memeriksa…" : "Masuk")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .liquidPrimaryButton()
                    .disabled(isSubmitting || email.isEmpty || password.isEmpty)
                }
                .padding(22)
                .liquidGlassCard(cornerRadius: 30)
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

// MARK: - Couple Profile Binding Setup View

struct ProfileSetupView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @State private var busyProfile: CoupleProfile?
    private var theme: ThemeEngine { ThemeEngine.shared }

    var body: some View {
        VStack(spacing: 24) {
            BundledImage("logo-couple-3d")
                .scaledToFit()
                .frame(width: 78, height: 78)

            VStack(spacing: 6) {
                Text(AppStrings.t("Pilih Profil Anda", en: "Choose Your Profile"))
                    .font(AppType.screenTitle)
                    .foregroundStyle(theme.ink)
                Text(AppStrings.t("Akun ini akan ditautkan ke profil pilihan Anda agar sinkron di Web & iOS.", en: "This account links to your profile and stays synced across devices."))
                    .font(.subheadline)
                    .foregroundStyle(theme.secondaryInk)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal)

            LiquidGlassGroup(spacing: 14) {
                HStack(spacing: 14) {
                    ForEach(CoupleProfile.allCases) { profile in
                        Button {
                            Task {
                                busyProfile = profile
                                await store.claimProfile(profile)
                                busyProfile = nil
                            }
                        } label: {
                            VStack(spacing: 10) {
                                BundledImage(MoodExpression.bahagia.bundledAssetName(for: profile))
                                    .scaledToFit()
                                    .frame(height: 112)
                                Text(profile.rawValue)
                                    .font(.title3.weight(.heavy))
                                    .foregroundStyle(theme.ink)
                                Text(profile.roleSubtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 18)
                            .padding(.horizontal, 12)
                            .liquidGlassCard(
                                cornerRadius: 26,
                                tint: profile.accentColor.opacity(0.18),
                                interactive: true
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(busyProfile != nil)
                    }
                }
            }

            if let error = store.authError {
                Text(error)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
            }
        }
        .padding(24)
    }
}

// MARK: - Authentic Native iOS Passcode + Instant Face ID Security Lock View (/unslop)

struct PinLockView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @State private var input = ""
    @State private var hasError = false
    @State private var shakeOffset: CGFloat = 0
    @State private var didAttemptFaceIDThisSession = false

    private var theme: ThemeEngine { ThemeEngine.shared }
    private let columns = Array(repeating: GridItem(.fixed(76), spacing: 24), count: 3)

    private static let keySpec: [(digit: String, letters: String)] = [
        ("1", ""), ("2", "ABC"), ("3", "DEF"),
        ("4", "GHI"), ("5", "JKL"), ("6", "MNO"),
        ("7", "PQRS"), ("8", "TUV"), ("9", "WXYZ")
    ]

    var body: some View {
        let _ = theme.palette

        VStack(spacing: 0) {
            Spacer(minLength: 40)

            // Quiet iOS Lock Header
            VStack(spacing: 12) {
                Image(systemName: store.settings.useFaceID ? "faceid" : "lock.fill")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(theme.ink)

                Text("Savero & Soffie")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.ink)

                Text(hasError
                     ? AppStrings.t("PIN tidak sesuai", en: "Incorrect Passcode")
                     : AppStrings.t("Masukkan kode sandi", en: "Enter Passcode"))
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(hasError ? SemanticPalette.destructive : theme.secondaryInk)
            }

            // Authentic iOS 4-Dot Passcode Indicator with Horizontal Shake
            HStack(spacing: 20) {
                ForEach(0..<4, id: \.self) { index in
                    let filled = index < input.count
                    Circle()
                        .fill(hasError ? SemanticPalette.destructive : (filled ? theme.ink : Color.clear))
                        .frame(width: 13, height: 13)
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    hasError ? SemanticPalette.destructive : theme.ink.opacity(filled ? 1.0 : 0.45),
                                    lineWidth: 1.4
                                )
                        }
                        .scaleEffect(filled ? 1.08 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: filled)
                }
            }
            .offset(x: shakeOffset)
            .padding(.top, 24)
            .padding(.bottom, 36)

            // Native Apple iOS Passcode Keypad (76pt Translucent Circles + Sub-Letters)
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(Self.keySpec, id: \.digit) { item in
                    iosKeypadCircle(digit: item.digit, letters: item.letters) {
                        appendDigit(item.digit)
                    }
                }

                // Bottom-Left: Face ID Trigger
                Button {
                    Task { _ = await store.authenticateWithBiometrics() }
                } label: {
                    Image(systemName: "faceid")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(store.settings.useFaceID ? theme.ink : theme.mutedInk.opacity(0.4))
                        .frame(width: 76, height: 76)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!store.settings.useFaceID)
                .accessibilityLabel(AppStrings.t("Buka dengan Face ID", en: "Unlock with Face ID"))

                iosKeypadCircle(digit: "0", letters: "") {
                    appendDigit("0")
                }

                // Bottom-Right: Clean Backspace
                Button {
                    Haptics.tap()
                    if !input.isEmpty { input.removeLast() }
                    hasError = false
                } label: {
                    Image(systemName: "delete.left")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(input.isEmpty ? theme.mutedInk.opacity(0.45) : theme.ink)
                        .frame(width: 76, height: 76)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(input.isEmpty)
                .accessibilityLabel(AppStrings.t("Hapus digit", en: "Delete digit"))
            }

            Spacer(minLength: 28)

            // Quiet Secondary Link (No heavy pill chrome)
            Button {
                Haptics.tap()
                var next = store.settings
                next.isGuestMode = true
                store.saveSettings(next)
                store.isLocked = false
            } label: {
                Text(AppStrings.t("Mode Tamu", en: "Guest Mode"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.secondaryInk)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 24)
        .onAppear {
            triggerFaceIDImmediatelyIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                didAttemptFaceIDThisSession = false
            } else if phase == .active {
                triggerFaceIDImmediatelyIfNeeded()
            }
        }
    }

    private func triggerFaceIDImmediatelyIfNeeded() {
        guard store.settings.useFaceID, !didAttemptFaceIDThisSession else { return }
        didAttemptFaceIDThisSession = true
        Task {
            _ = await store.authenticateWithBiometrics()
        }
    }

    private func iosKeypadCircle(digit: String, letters: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: -2) {
                Text(digit)
                    .font(.system(size: 31, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(theme.ink)

                if !letters.isEmpty {
                    Text(letters)
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(theme.secondaryInk)
                }
            }
            .frame(width: 76, height: 76)
            .background(
                theme.ink.opacity(theme.isLight ? 0.065 : 0.12),
                in: Circle()
            )
            .overlay(
                Circle().strokeBorder(theme.ink.opacity(theme.isLight ? 0.08 : 0.09), lineWidth: 0.5)
            )
        }
        .buttonStyle(GelatinousPressStyle(scale: 0.93))
    }

    private func appendDigit(_ digit: String) {
        guard input.count < 4 else { return }
        Haptics.tap()
        SoundEngine.shared.playTap()
        input.append(digit)
        hasError = false

        if input.count == 4 {
            if input == store.settings.pin {
                Haptics.success()
                SoundEngine.shared.playSuccess()
                Task {
                    try? await Task.sleep(for: .milliseconds(90))
                    withAnimation(.easeOut(duration: 0.22)) {
                        store.isLocked = false
                    }
                }
            } else {
                Haptics.error()
                hasError = true
                runWrongPinShake()
                Task {
                    try? await Task.sleep(for: .milliseconds(480))
                    input = ""
                    hasError = false
                }
            }
        }
    }

    private func runWrongPinShake() {
        Task { @MainActor in
            let pattern: [CGFloat] = [-12, 12, -9, 9, -4, 0]
            for offset in pattern {
                withAnimation(.easeInOut(duration: 0.055)) {
                    shakeOffset = offset
                }
                try? await Task.sleep(for: .milliseconds(55))
            }
        }
    }
}
