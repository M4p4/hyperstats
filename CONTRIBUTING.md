# Contributing

Bug reports, ideas and pull requests are welcome.

## Building

You need macOS 14 or later and either Xcode or the Xcode Command Line Tools
(`xcode-select --install`). There are no dependencies to install.

```sh
make build      # build/HyperStats.app
make install    # build, copy to /Applications and launch
make test       # run the tests
make lint       # SwiftLint; install it with `brew install swiftlint`
```

The scripts behind these targets live in `Scripts/`. Sources are in `Sources/HyperStats`, tests in `Tests`.
The app is plain Swift, SwiftUI and Swift Charts, compiled with `swiftc` directly.

`HyperStats --snapshot <dir> --demo` renders the menu bar item and every pane to PNG files from a
demo account, which is the quick way to check a UI change. `make screenshots` re-renders the README
images the same way.

CI runs SwiftLint, ShellCheck, the tests and a universal build on every pull request.

## How it gets data

| Data | Source |
| --- | --- |
| Prices | `POST /info` `allMids` (all dexes), every 3 s |
| Markets, 24h stats, funding | `metaAndAssetCtxs` per dex, refreshed in rotation |
| Candles | `candleSnapshot`, refreshed while the chart is visible |
| Positions, orders, TP/SL triggers | WebSocket: `allDexsClearinghouseState`, `openOrders`, `orderUpdates` |
| Coin icons | `app.hyperliquid.xyz/coins/<coin>.svg`, cached on disk |

Settings and alerts are stored in `UserDefaults` under `com.m4p4.hyperstats`.

## Making a change

1. Branch off `main` (`feat/…`, `fix/…`, `docs/…`).
2. Make the change. Keep it focused; unrelated cleanups are easier to review separately.
3. Add or update tests in `Tests/` for logic changes. The tests are plain Swift with a small
   harness in `Tests/Harness.swift`, and they must not touch the network.
4. Run `make test` and `make lint`.
5. For UI changes, render the panes with `build/HyperStats.app/Contents/MacOS/HyperStats --snapshot <dir> --demo`
   and attach before/after images to the pull request. If the README images are affected,
   run `make screenshots` and commit the result.
6. Open a pull request. Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/)
   (`feat: …`, `fix: …`, `docs: …`).

## Ground rules

- **Read-only.** HyperStats works from a public wallet address and must never need a private key,
  an API wallet or a signature. Features that place, change or cancel orders are out of scope.
- **No dependencies.** The app builds with `swiftc` and the system frameworks alone.
- **No real accounts in screenshots.** Use the demo account (`--demo`).

## Releasing

For maintainers. Pushing a version tag builds a universal app and publishes a GitHub release with
`HyperStats.dmg`, `HyperStats.zip` and `checksums.txt`:

```sh
git tag v1.2.3
git push origin v1.2.3
```

The app's version comes from the tag. A tag with a suffix, such as `v1.3.0-beta.1`, is published as
a pre-release. The text at the top of every release's notes is in `.github/release-notes.md`.
