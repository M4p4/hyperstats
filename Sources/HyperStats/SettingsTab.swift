import SwiftUI

struct SettingsTab: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var updates: UpdateModel
    @State private var walletText = ""
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?
    @FocusState private var walletFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 10) {
                    walletSection
                    menuBarSection
                    soundSection
                    generalSection
                    updatesSection.id("updates")
                    footer
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.never)
            .onAppear {
                walletText = store.settings.wallet
                reveal(proxy)
            }
            .onChange(of: updates.revealInSettings) { reveal(proxy) }
        }
    }

    // MARK: Wallet

    private var walletSection: some View {
        let trimmed = walletText.trimmingCharacters(in: .whitespacesAndNewlines)
        let valid = isValidWallet(trimmed)
        let changed = trimmed != store.settings.wallet

        return VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "Wallet")
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    TextField("0x… public address", text: $walletText)
                        .modifier(FieldStyle(focused: walletFocused))
                        .font(.system(size: 11.5, design: .monospaced))
                        .focused($walletFocused)
                        .onSubmit { if valid || trimmed.isEmpty { save(trimmed) } }
                    if changed {
                        Button(trimmed.isEmpty ? "Remove" : "Save") { save(trimmed) }
                            .buttonStyle(AccentButtonStyle(enabled: valid || trimmed.isEmpty))
                            .disabled(!(valid || trimmed.isEmpty))
                    }
                }
                if !trimmed.isEmpty && !valid {
                    Label("That doesn't look like an address (0x followed by 40 hex characters).", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5)).foregroundStyle(Theme.warn)
                } else if store.hasWallet && !changed {
                    Label(store.streamConnected ? "Connected — live positions and orders" : "Connecting…",
                          systemImage: store.streamConnected ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                        .font(.system(size: 10.5)).foregroundStyle(store.streamConnected ? Theme.up : Theme.warn)
                } else {
                    Text("Read-only. HyperStats never asks for a private key or seed phrase and cannot trade or move funds.")
                        .font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .card()
        }
    }

    private func save(_ wallet: String) {
        store.setWallet(wallet)
        walletText = wallet
        walletFocused = false
    }

    // MARK: Menu bar

    private var menuBarSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "Menu bar")
            VStack(spacing: 0) {
                row("Rotate through") {
                    Picker("", selection: $store.settings.rotationSource) {
                        ForEach(RotationSource.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                divider
                row("Switch every") {
                    HStack(spacing: 8) {
                        Slider(value: $store.settings.rotationInterval, in: 2...30, step: 1)
                            .controlSize(.small)
                            .frame(width: 130)
                        Text("\(Int(store.settings.rotationInterval))s")
                            .numFont(11.5).foregroundStyle(Theme.dim)
                            .frame(width: 26, alignment: .trailing)
                    }
                }
            }
            .card(padding: 0)
            Text("Each position is shown in turn with its own PnL. Favorites (the ★ markets) are used when you have no open positions.")
                .font(.system(size: 10.5)).foregroundStyle(Theme.faint).padding(.horizontal, 2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Sounds

    private var soundSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "Sounds")
            VStack(spacing: 0) {
                row("Price alert") { SoundMenu(selection: $store.settings.alertSound) }
                divider
                row("Take profit hit") { SoundMenu(selection: $store.settings.takeProfitSound) }
                divider
                row("Stop loss hit") { SoundMenu(selection: $store.settings.stopLossSound) }
                divider
                row("Position opened") { SoundMenu(selection: $store.settings.positionOpenedSound) }
                divider
                row("Position closed") { SoundMenu(selection: $store.settings.positionClosedSound) }
                divider
                row("Volume") {
                    HStack(spacing: 6) {
                        Image(systemName: "speaker.fill").font(.system(size: 9)).foregroundStyle(Theme.faint)
                        Slider(value: $store.settings.volume, in: 0.05...1)
                            .controlSize(.small)
                            .frame(width: 130)
                        Image(systemName: "speaker.wave.3.fill").font(.system(size: 9)).foregroundStyle(Theme.faint)
                    }
                }
                divider
                toggleRow("Alarm mode — repeat the sound until I open HyperStats", $store.settings.loopAlarm)
            }
            .card(padding: 0)
        }
    }

    // MARK: General

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "General")
            VStack(spacing: 0) {
                toggleRow("Notification Center banners", $store.settings.notifications)
                divider
                row("Launch at login") {
                    Toggle("", isOn: Binding(get: { launchAtLogin }, set: { on in
                        loginError = LoginItem.set(on)
                        launchAtLogin = LoginItem.isEnabled
                    }))
                    .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                }
            }
            .card(padding: 0)
            if let loginError {
                Text(loginError).font(.system(size: 10.5)).foregroundStyle(Theme.warn).padding(.horizontal, 2)
            }
        }
    }

    // MARK: Updates

    /// "Check for Updates…" in the menu opens Settings with the Updates section in view.
    private func reveal(_ proxy: ScrollViewProxy) {
        guard updates.revealInSettings else { return }
        updates.revealInSettings = false
        // Wait for the pane (and an update banner above it) to settle before scrolling.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            proxy.scrollTo("updates", anchor: .bottom)
        }
    }

    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: "Updates")
            VStack(spacing: 0) {
                row("Version \(updates.currentVersion)") {
                    Text(updateStatus.text)
                        .font(.system(size: 11)).foregroundStyle(updateStatus.color)
                        .lineLimit(2).multilineTextAlignment(.trailing)
                    if let release = updates.offered, updates.state == .available(release) {
                        Button("Install and relaunch") { Task { await updates.install() } }
                            .buttonStyle(GhostButtonStyle(color: Theme.accent))
                    } else {
                        Button("Check now") { Task { await updates.check(manual: true) } }
                            .buttonStyle(GhostButtonStyle())
                            .disabled(!updates.supported || updates.state == .checking || isInstalling)
                    }
                }
                divider
                toggleRow("Check for updates automatically", $store.settings.autoCheckUpdates)
                divider
                toggleRow("Install updates automatically", $store.settings.autoInstallUpdates)
                    .disabled(!store.settings.autoCheckUpdates)
                    .opacity(store.settings.autoCheckUpdates ? 1 : 0.45)
            }
            .card(padding: 0)
            Text("Updates come from HyperStats' releases on GitHub and are installed only if they carry the developer's signature. Automatic installs wait until this window is closed.")
                .font(.system(size: 10.5)).foregroundStyle(Theme.faint).padding(.horizontal, 2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var isInstalling: Bool {
        if case .installing = updates.state { return true }
        return false
    }

    private var updateStatus: (text: String, color: Color) {
        guard updates.supported else { return ("Development build, updates are off", Theme.faint) }
        switch updates.state {
        case .idle: return ("", Theme.dim)
        case .checking: return ("Checking…", Theme.dim)
        case .upToDate: return ("Up to date", Theme.up)
        case .available(let release): return ("\(release.version) is available", Theme.accent)
        case .installing(let release): return ("Installing \(release.version)…", Theme.accent)
        case .failed(let message, _): return (message, Theme.warn)
        }
    }

    private var footer: some View {
        HStack {
            Text("HyperStats \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev") · unofficial, not affiliated with Hyperliquid")
                .font(.system(size: 10)).foregroundStyle(Theme.faint)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(GhostButtonStyle(color: Theme.down))
        }
        .padding(.top, 4)
    }

    // MARK: Row helpers

    private var divider: some View { Divider().overlay(Theme.stroke) }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            content()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
    }

    private func toggleRow(_ title: String, _ binding: Binding<Bool>) -> some View {
        row(title) {
            Toggle("", isOn: binding).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
    }
}
