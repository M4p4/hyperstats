import Foundation

/// A store on a throwaway defaults suite. It is never started, so nothing touches the network.
@MainActor
private func withStore(_ body: (AppStore, () -> AppStore) -> Void) {
    let suite = "hyperstats.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    body(AppStore(defaults: defaults)) { AppStore(defaults: defaults) }
}

@MainActor
func storeTests() {
    Expect.suite("a fresh store has sensible defaults") {
        withStore { store, _ in
            Expect.equal(store.settings, AppSettings())
            Expect.yes(!store.hasWallet)
            Expect.yes(store.alerts.isEmpty && store.events.isEmpty && store.positions.isEmpty)
            Expect.equal(store.watchlist, ["BTC", "ETH", "HYPE"])
            Expect.equal(store.price("BTC"), nil)
            Expect.equal(store.dayChange("BTC"), nil)
            Expect.close(store.totalUnrealizedPnl, 0)
        }
    }

    Expect.suite("favorites toggle and the selection sticks") {
        withStore { store, _ in
            store.toggleFavorite("SOL")
            Expect.yes(store.isFavorite("SOL"))
            Expect.equal(store.watchlist, ["BTC", "ETH", "HYPE", "SOL"])
            store.toggleFavorite("ETH")
            Expect.yes(!store.isFavorite("ETH"))
            Expect.equal(store.watchlist, ["BTC", "HYPE", "SOL"])
            store.select("xyz:NVDA")
            Expect.equal(store.settings.selectedCoin, "xyz:NVDA")
        }
    }

    Expect.suite("settings, alerts and events persist") {
        withStore { store, reopen in
            store.settings.favorites = ["SOL"]
            store.settings.loopAlarm = true
            store.addAlert(coin: "BTC", price: 60_000, direction: .above, sound: "Glass", repeats: true, note: "Breakout")
            store.addAlert(coin: "ETH", price: 1_500, direction: .below, sound: nil, repeats: false, note: "")
            store.events = [AppEvent(kind: .takeProfit, coin: "SOL", title: "Take profit triggered · SOL", detail: "at 63")]

            let again = reopen()
            Expect.equal(again.settings, store.settings)
            Expect.equal(again.alerts.map(\.coin), ["ETH", "BTC"])       // newest first
            Expect.equal(again.alerts.last?.note, "Breakout")
            Expect.equal(again.alerts.last?.repeats, true)
            Expect.equal(again.alerts.last?.sound, "Glass")
            Expect.equal(again.events.map(\.title), ["Take profit triggered · SOL"])
        }
    }

    Expect.suite("hasWallet follows the saved address") {
        withStore { store, reopen in
            store.settings.wallet = "0x1234567890abcdef1234567890abcdef12345678"
            Expect.yes(store.hasWallet)
            Expect.yes(reopen().hasWallet)
            store.settings.wallet = "not a wallet"
            Expect.yes(!store.hasWallet)
        }
    }

    Expect.suite("alerts can be moved, disabled and deleted") {
        withStore { store, _ in
            store.addAlert(coin: "BTC", price: 60_000, direction: .above, sound: nil, repeats: false, note: "")
            let id = store.alerts[0].id
            store.setAlertEnabled(id, false)
            Expect.equal(store.alerts[0].enabled, false)

            // Dragging an alert line re-enables and re-arms it at the rounded price.
            store.moveAlert(id, to: 58_123.456)
            Expect.close(store.alerts[0].price, 58_123)
            Expect.equal(store.alerts[0].enabled, true)
            Expect.equal(store.alerts[0].armed, true)

            store.moveAlert(id, to: 0)
            Expect.close(store.alerts[0].price, 58_123)

            // Without a price for the market there is nothing to anchor a chart alert to.
            store.addAlertFromChart(coin: "BTC", price: 59_000)
            Expect.equal(store.alerts.count, 1)

            store.deleteAlert(id)
            Expect.yes(store.alerts.isEmpty)
        }
    }

    Expect.suite("the demo account stays empty without market data") {
        withStore { store, _ in
            store.enableDemo()
            Expect.yes(store.hasWallet)
            Expect.yes(store.positions.isEmpty)
            Expect.yes(!store.accountLoaded)
        }
    }
}
