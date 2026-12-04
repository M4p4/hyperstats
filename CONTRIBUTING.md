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

The scripts behind these targets live in `Scripts/`.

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
