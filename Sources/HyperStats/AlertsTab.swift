import SwiftUI

struct AlertsTab: View {
    @EnvironmentObject var store: AppStore

    @State private var priceText = ""
    @State private var direction: AlertDirection = .above
    @State private var directionTouched = false
    @State private var sound = ""              // "" → default alert sound
    @State private var repeats = false
    @State private var note = ""
    @FocusState private var priceFocused: Bool

    private var coin: String { store.alertDraftCoin }
    private var target: Double? { parsePrice(priceText) }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                composer

                SectionTitle(title: "Price alerts", trailing: store.alerts.isEmpty ? nil : "\(store.alerts.filter(\.enabled).count) active")
                if store.alerts.isEmpty {
                    EmptyState(icon: "bell.slash", title: "No alerts yet",
                               message: "Pick a market and a price above. HyperStats plays your sound and sends a notification when the price gets there.")
                } else {
                    VStack(spacing: 6) {
                        ForEach(store.alerts) { AlertRow(alert: $0) }
                    }
                }

                if !store.events.isEmpty {
                    HStack {
                        SectionTitle(title: "Recent activity")
                        Button("Clear") { store.clearEvents() }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.dim)
                    }
                    .padding(.top, 4)
                    VStack(spacing: 0) {
                        ForEach(Array(store.events.prefix(15).enumerated()), id: \.element.id) { i, event in
                            if i > 0 { Divider().overlay(Theme.stroke) }
                            EventRow(event: event)
                        }
                    }
                    .card(padding: 0)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .scrollIndicators(.never)
        .onChange(of: priceText) { _, _ in autoDirection() }
        .onChange(of: store.alertDraftCoin) { _, _ in
            priceText = ""
            directionTouched = false
        }
    }

    // MARK: New alert form

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    store.picker = .alert
                } label: {
                    HStack(spacing: 7) {
                        CoinIcon(coin: coin, size: 22)
                        Text(Market.symbol(of: coin)).font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.text)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.dim)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()
                Text("Now").font(.system(size: 10.5)).foregroundStyle(Theme.faint)
                Button {
                    if let p = store.price(coin) { priceText = fmtPrice(p).replacingOccurrences(of: ",", with: "") }
                    priceFocused = true
                } label: {
                    Text(fmtPrice(store.price(coin))).numFont(13, .semibold).foregroundStyle(Theme.text)
                }
                .buttonStyle(.plain)
                .help("Use current price as a starting point")
            }

            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    dirButton(.above, "arrow.up.right", "Above")
                    dirButton(.below, "arrow.down.right", "Below")
                }
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.28)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))

                TextField("Target price", text: $priceText)
                    .modifier(FieldStyle(focused: priceFocused))
                    .monospacedDigit()
                    .focused($priceFocused)
                    .onSubmit(add)
            }

            TextField("Note (optional)", text: $note)
                .modifier(FieldStyle())
                .onSubmit(add)

            HStack(spacing: 10) {
                SoundMenu(selection: $sound, allowDefault: true)
                Toggle(isOn: $repeats) {
                    Text("Repeat").font(.system(size: 11.5)).foregroundStyle(Theme.dim)
                }
                .toggleStyle(.checkbox)
                .help("Fire every time the price crosses this level, instead of once")
                Spacer()
                Button("Add alert", action: add)
                    .buttonStyle(AccentButtonStyle(enabled: target != nil))
                    .disabled(target == nil)
            }

            if let hint {
                Text(hint).font(.system(size: 10.5)).foregroundStyle(Theme.faint)
            }
        }
        .card()
    }

    private var hint: String? {
        guard let target, let now = store.price(coin), now > 0 else {
            return priceText.isEmpty ? nil : "Enter a valid price."
        }
        let already = direction == .above ? now >= target : now <= target
        if already {
            return "Price is already \(direction == .above ? "above" : "below") this level — the alert fires on the next price update."
        }
        return "\(fmtPct((target - now) / now)) from the current price."
    }

    private func dirButton(_ d: AlertDirection, _ icon: String, _ title: String) -> some View {
        let selected = direction == d
        let color = d == .above ? Theme.up : Theme.down
        return Button {
            direction = d
            directionTouched = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(selected ? color : Theme.faint)
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(selected ? color.opacity(0.15) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Picks above/below from where the target sits relative to the current price.
    private func autoDirection() {
        guard !directionTouched, let target, let now = store.price(coin) else { return }
        direction = target >= now ? .above : .below
    }

    private func add() {
        guard let target else { return }
        store.addAlert(coin: coin, price: target, direction: direction,
                       sound: sound.isEmpty ? nil : sound, repeats: repeats,
                       note: note.trimmingCharacters(in: .whitespaces))
        priceText = ""
        note = ""
        directionTouched = false
        priceFocused = false
    }
}

// MARK: - Rows

private struct AlertRow: View {
    @EnvironmentObject var store: AppStore
    let alert: PriceAlert

    var body: some View {
        let a = alert
        let now = store.price(a.coin)
        let color = a.direction == .above ? Theme.up : Theme.down

        HStack(spacing: 10) {
            CoinIcon(coin: a.coin, size: 26)
                .opacity(a.enabled ? 1 : 0.45)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(Market.symbol(of: a.coin)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    Image(systemName: a.direction == .above ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 9.5, weight: .bold)).foregroundStyle(color)
                    Text(fmtPrice(a.price)).numFont(13, .semibold).foregroundStyle(Theme.text)
                    if a.repeats { Image(systemName: "repeat").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Theme.faint) }
                }
                Text(subtitle(now: now))
                    .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(Theme.faint).lineLimit(1)
            }
            .opacity(a.enabled ? 1 : 0.55)
            Spacer()
            Toggle("", isOn: Binding(get: { a.enabled }, set: { store.setAlertEnabled(a.id, $0) }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
            Button {
                store.deleteAlert(a.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.faint)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Delete alert")
        }
        .card(padding: 10)
    }

    private func subtitle(now: Double?) -> String {
        var parts: [String] = []
        if !alert.enabled, let t = alert.lastTriggered {
            parts.append("Triggered \(relativeTime(t))")
        } else if let now, now > 0 {
            parts.append("\(fmtPct((alert.price - now) / now)) away")
        }
        if let t = alert.lastTriggered, alert.enabled { parts.append("last hit \(relativeTime(t))") }
        if let s = alert.sound { parts.append("♪ \(s)") }
        if !alert.note.isEmpty { parts.append(alert.note) }
        return parts.joined(separator: " · ")
    }
}

private struct EventRow: View {
    let event: AppEvent

    private var icon: (String, Color) {
        switch event.kind {
        case .priceAlert: return ("bell.fill", Theme.warn)
        case .takeProfit: return ("checkmark.seal.fill", Theme.up)
        case .stopLoss: return ("shield.lefthalf.filled", Theme.down)
        case .positionOpened: return ("plus.circle.fill", Theme.accent)
        case .positionClosed: return ("minus.circle.fill", Theme.dim)
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon.0).font(.system(size: 12)).foregroundStyle(icon.1).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                Text(event.detail).font(.system(size: 10.5)).foregroundStyle(Theme.faint).lineLimit(1)
            }
            Spacer()
            Text(relativeTime(event.date)).font(.system(size: 10)).foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
    }
}

// MARK: - Sound picker

struct SoundMenu: View {
    @EnvironmentObject var store: AppStore
    @Binding var selection: String
    var allowDefault = false

    var body: some View {
        HStack(spacing: 4) {
            Menu {
                if allowDefault {
                    Button("Default (\(store.settings.alertSound.isEmpty ? "None" : store.settings.alertSound))") { selection = "" }
                } else {
                    Button("None") { selection = "" }
                }
                Divider()
                ForEach(SoundPlayer.available, id: \.self) { name in
                    Button(name) {
                        selection = name
                        store.previewSound(name)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "speaker.wave.2.fill").font(.system(size: 9.5))
                    Text(selection.isEmpty ? (allowDefault ? "Default sound" : "None") : selection)
                        .font(.system(size: 11.5, weight: .medium))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(Theme.dim)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.06)))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()

            Button {
                store.previewSound(selection.isEmpty && allowDefault ? store.settings.alertSound : selection)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.dim)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Preview")
        }
    }
}
