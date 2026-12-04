<div align="center">
  <img src="docs/icon.png" width="128" height="128" alt="HyperStats icon">
  <h1>HyperStats</h1>
  <p><b>Your Hyperliquid positions, prices and alerts in the macOS menu bar.</b></p>

  [![Latest release](https://img.shields.io/github/v/release/M4p4/hyperstats?style=flat-square&color=50d2c1)](https://github.com/M4p4/hyperstats/releases/latest)
  [![CI](https://img.shields.io/github/actions/workflow/status/M4p4/hyperstats/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/M4p4/hyperstats/actions/workflows/ci.yml)
  [![macOS 14+](https://img.shields.io/badge/macOS-14%2B-0b1215?style=flat-square)](#install)
  [![License: MIT](https://img.shields.io/github/license/M4p4/hyperstats?style=flat-square)](LICENSE)
  [![Downloads](https://img.shields.io/github/downloads/M4p4/hyperstats/total?style=flat-square)](https://github.com/M4p4/hyperstats/releases)

  <img src="docs/screenshots/menubar.gif" width="820" alt="HyperStats in the menu bar, rotating through open positions">
  <br><br>
  <img src="docs/screenshots/window.png" width="820" alt="The HyperStats window: positions, watchlist and open orders next to a candlestick chart">
</div>

HyperStats is an unofficial, read-only companion for [Hyperliquid](https://app.hyperliquid.xyz/) perps.
It needs only your public wallet address and talks only to Hyperliquid's public API. It never asks
for a private key, and it cannot trade or move funds.

## Install

**[Download HyperStats.dmg](https://github.com/M4p4/hyperstats/releases/latest/download/HyperStats.dmg)**,
open it and drag HyperStats to Applications. It runs on macOS 14 (Sonoma) or later, on Apple silicon
and Intel.

> [!IMPORTANT]
> HyperStats is not notarized, because that takes a paid Apple Developer account. macOS therefore
> blocks the first launch. You only need to allow it once, in either of these ways:
>
> - **Terminal:** `xattr -dr com.apple.quarantine /Applications/HyperStats.app`
> - **System Settings:** open HyperStats, dismiss the warning, then go to
>   System Settings → Privacy & Security and click **Open Anyway**.

Then click the menu bar item, open **Settings** (the gear) and paste your wallet address.
Right-click the item for **Open Hyperliquid** and **Quit**.

Every release also has a plain `HyperStats.zip` and a `checksums.txt` with SHA-256 sums.
To build it yourself instead, see [Development](#development).

## Features

<div align="center">
  <img src="docs/screenshots/tour.gif" width="820" alt="A walk through the window: charts, the market selector, alerts and settings">
</div>

- **Menu bar item.** Your open positions take turns in a compact two-line item: coin icon, symbol and
  price on top, `PnL -$16.87` below. Starred markets can join the rotation (showing `24h +1.23%`),
  and they fill in when you have no open positions.
- **Positions, watchlist and orders.** Equity, margin used and withdrawable balance, every open
  position with its PnL and return, a watchlist with 24-hour sparklines, and your open orders.
- **Candlestick chart.** 5m, 15m, 1h, 4h and 1d candles for the selected market, with your entry,
  liquidation, take-profit and stop-loss levels drawn on it, plus volume, open interest and funding.
- **Alerts on the chart.** Click the chart to set an alert at that price, drag the line to move it,
  click × to delete it.
- **Price alerts.** Above or below a price, one-shot or repeating, with an optional note and its
  own sound. Alerts show up as Notification Center banners and in a recent-activity log.
- **Trade notifications.** Separate sounds for take profit hit, stop loss hit, position opened and
  position closed.
- **Alarm mode.** Repeats the sound until you open HyperStats, for the alerts you must not miss.
- **Every perp market.** A searchable selector covering the core dex and builder dexes such as XYZ
  (stocks, indices, commodities).
- **Launch at login**, if you want it always there.

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/chart-alert.png" alt="An alert line set on the chart"><br><sub><b>Alerts on the chart.</b> Click to set, drag to move.</sub></td>
    <td width="50%"><img src="docs/screenshots/alerts.png" alt="The alerts pane with price alerts and recent activity"><br><sub><b>Price alerts.</b> Notes, sounds, repeat, and an activity log.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/alarm.png" alt="A triggered alert shown as a banner"><br><sub><b>When an alert fires.</b> A banner in the window and a bell in the menu bar.</sub></td>
    <td width="50%"><img src="docs/screenshots/markets.png" alt="The market selector"><br><sub><b>Markets.</b> Search every perp, filter by dex, star your favorites.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/settings.png" alt="The settings pane"><br><sub><b>Settings.</b> Wallet, menu bar rotation, sounds and alarm mode.</sub></td>
    <td width="50%"></td>
  </tr>
</table>

The screenshots show a demo account with made-up positions; the market data in them is real.

## Privacy

- HyperStats only ever reads. The one thing it knows about you is the wallet address you paste in,
  which is public on-chain anyway.
- It connects to `api.hyperliquid.xyz` for data and to `app.hyperliquid.xyz` for coin icons, and to
  nothing else. There is no analytics, telemetry or account.
- Settings and alerts stay on your Mac, in `UserDefaults` under `com.m4p4.hyperstats`.

## FAQ

**Does it need my private key or an API wallet?**
No. It uses the public info endpoint, which only takes a wallet address.

**macOS says the app can't be opened.**
That is Gatekeeper reacting to an app that isn't notarized. See the note under [Install](#install).

**The menu bar shows markets I have no position in.**
With no open positions it falls back to your starred markets, so the item is never empty. Under
Settings → Menu bar you can choose between positions, favorites, or both, and how often it switches.

**How do I reset everything?**
Quit HyperStats and run `defaults delete com.m4p4.hyperstats`.

**Can it place or close orders?**
No, and it is not planned. Staying read-only is what lets it work without any key.

## How it gets data

| Data | Source |
| --- | --- |
| Prices | `POST /info` `allMids` (all dexes), every 3 s |
| Markets, 24h stats, funding | `metaAndAssetCtxs` per dex, refreshed in rotation |
| Candles | `candleSnapshot`, refreshed while the chart is visible |
| Positions, orders, TP/SL triggers | WebSocket: `allDexsClearinghouseState`, `openOrders`, `orderUpdates` |
| Coin icons | `app.hyperliquid.xyz/coins/<coin>.svg`, cached on disk |

## Development

Plain Swift, SwiftUI and Swift Charts with no dependencies. There is no Xcode project: the scripts
call `swiftc` directly, so the Xcode Command Line Tools are enough.

```sh
make build        # build/HyperStats.app
make install      # build, copy to /Applications and launch
make test         # run the tests
make lint         # SwiftLint (brew install swiftlint)
make screenshots  # re-render the README images
```

- Sources are in `Sources/HyperStats`, tests in `Tests`.
- `HyperStats --snapshot <dir> --demo` renders the menu bar item and every pane to PNG files using a
  demo account, which is handy for checking UI changes. Pass `--wallet 0x…` instead of `--demo` to
  render a real account.
- CI runs the linters, the tests and a universal build on every pull request.

See [CONTRIBUTING.md](CONTRIBUTING.md) for more.

### Releasing

Pushing a version tag builds a universal app and publishes a GitHub release with the DMG, the zip
and checksums:

```sh
git tag v1.2.3
git push origin v1.2.3
```

The app's version comes from the tag. A tag with a suffix, such as `v1.3.0-beta.1`, is published as
a pre-release.

## License

[MIT](LICENSE)

HyperStats is not affiliated with or endorsed by Hyperliquid. It is a monitoring tool and nothing
in it is financial advice.
