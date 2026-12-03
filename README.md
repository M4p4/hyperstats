# HyperStats

A macOS menu bar app for keeping an eye on [Hyperliquid](https://app.hyperliquid.xyz/) perps.
Unofficial and read-only: it uses only your public wallet address and Hyperliquid's public API.
It never asks for a private key and cannot trade or move funds.

## What it does

- **Menu bar** – shows your open positions one after another, each with its own PnL. Favorite
  markets can be added to the rotation and are used when you have no open positions.
- **Layout configurator** – in Settings, build the menu bar item from drag-and-drop blocks (symbol,
  price, PnL, ROE, side, leverage, 24h change, labels, …) on one or two lines, separately for
  markets with and without a position. Three layouts are built in and you can save your own.
- **Markets** – searchable selector for every perp market (core and builder dexes such as XYZ),
  candlestick chart (5m–1d) with your entry, liquidation, TP/SL and alert levels drawn on it.
- **Portfolio** – equity, margin and every open position with its stop losses and take profits
  (distance from price and estimated PnL), plus all other open orders.
- **Alerts** – price alarms per market (above/below, one-shot or repeating, optional note and
  per-alert sound), with Notification Center banners and a recent-activity log.
- **Sounds** – separate sounds for price alerts, take profit hit, stop loss hit, position opened
  and position closed; volume; and an "alarm mode" that repeats until you open the app.

## Build and install

Requires macOS 14+ and either Xcode or the Xcode Command Line Tools.

```sh
Scripts/build-app.sh --install   # builds, copies to /Applications, launches
Scripts/build-app.sh             # just builds build/HyperStats.app
```

Then click the menu bar item → **Settings** → paste your wallet address. Right-click the item for Quit.

The app is ad-hoc signed for local use. "Launch at login" works best from `/Applications`.

## How it gets data

| Data | Source |
| --- | --- |
| Prices | `POST /info` `allMids` (all dexes), every 3 s |
| Markets, 24h stats, funding | `metaAndAssetCtxs` per dex, refreshed in rotation |
| Candles | `candleSnapshot`, refreshed while the chart is visible |
| Positions, orders, TP/SL triggers | WebSocket: `allDexsClearinghouseState`, `openOrders`, `orderUpdates` |
| Coin icons | `app.hyperliquid.xyz/coins/<coin>.svg`, cached on disk |

Settings and alerts are stored in `UserDefaults` (`com.m4p4.hyperstats`).

## Development

Plain Swift + SwiftUI + Swift Charts, no dependencies. Sources are in `Sources/HyperStats`.

`HyperStats --snapshot <dir> [--wallet 0x…]` renders the menu bar item and every tab to PNGs
using live data and a throwaway settings store — handy for checking UI changes.
