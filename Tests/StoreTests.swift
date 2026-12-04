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
    T.suite("a fresh store has sensible defaults") {
        withStore { store, _ in
            T.equal(store.settings, AppSettings())
            T.yes(!store.hasWallet)
            T.yes(store.alerts.isEmpty && store.events.isEmpty && store.positions.isEmpty)
            T.equal(store.watchlist, ["BTC", "ETH", "HYPE"])
            T.equal(store.price("BTC"), nil)
            T.equal(store.dayChange("BTC"), nil)
            T.close(store.totalUnrealizedPnl, 0)
        }
    }

    T.suite("favorites toggle and the selection sticks") {
        withStore { store, _ in
            store.toggleFavorite("SOL")
            T.yes(store.isFavorite("SOL"))
            T.equal(store.watchlist, ["BTC", "ETH", "HYPE", "SOL"])
            store.toggleFavorite("ETH")
            T.yes(!store.isFavorite("ETH"))
            T.equal(store.watchlist, ["BTC", "HYPE", "SOL"])
            store.select("xyz:NVDA")
            T.equal(store.settings.selectedCoin, "xyz:NVDA")
        }
    }

    T.suite("settings, alerts and events persist") {
        withStore { store, reopen in
            store.settings.favorites = ["SOL"]
            store.settings.loopAlarm = true
            store.addAlert(coin: "BTC", price: 60_000, direction: .above, sound: "Glass", repeats: true, note: "Breakout")
            store.addAlert(coin: "ETH", price: 1_500, direction: .below, sound: nil, repeats: false, note: "")
            store.events = [AppEvent(kind: .takeProfit, coin: "SOL", title: "Take profit triggered · SOL", detail: "at 63")]

            let again = reopen()
            T.equal(again.settings, store.settings)
            T.equal(again.alerts.map(\.coin), ["ETH", "BTC"])       // newest first
            T.equal(again.alerts.last?.note, "Breakout")
            T.equal(again.alerts.last?.repeats, true)
            T.equal(again.alerts.last?.sound, "Glass")
            T.equal(again.events.map(\.title), ["Take profit triggered · SOL"])
        }
    }

    T.suite("hasWallet follows the saved address") {
        withStore { store, reopen in
            store.settings.wallet = "0x1234567890abcdef1234567890abcdef12345678"
            T.yes(store.hasWallet)
            T.yes(reopen().hasWallet)
            store.settings.wallet = "not a wallet"
            T.yes(!store.hasWallet)
        }
    }

    T.suite("alerts can be moved, disabled and deleted") {
        withStore { store, _ in
            store.addAlert(coin: "BTC", price: 60_000, direction: .above, sound: nil, repeats: false, note: "")
            let id = store.alerts[0].id
            store.setAlertEnabled(id, false)
            T.equal(store.alerts[0].enabled, false)

            // Dragging an alert line re-enables and re-arms it at the rounded price.
            store.moveAlert(id, to: 58_123.456)
            T.close(store.alerts[0].price, 58_123)
            T.equal(store.alerts[0].enabled, true)
            T.equal(store.alerts[0].armed, true)

            store.moveAlert(id, to: 0)
            T.close(store.alerts[0].price, 58_123)

            // Without a price for the market there is nothing to anchor a chart alert to.
            store.addAlertFromChart(coin: "BTC", price: 59_000)
            T.equal(store.alerts.count, 1)

            store.deleteAlert(id)
            T.yes(store.alerts.isEmpty)
        }
    }

    T.suite("the demo account stays empty without market data") {
        withStore { store, _ in
            store.enableDemo()
            T.yes(store.hasWallet)
            T.yes(store.positions.isEmpty)
            T.yes(!store.accountLoaded)
        }
    }
}
