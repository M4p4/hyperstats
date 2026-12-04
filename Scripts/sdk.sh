# shellcheck shell=bash
# Sourced by the other scripts. Sets ARCH, TARGET and SDK.
#
# Recent SDKs implement @State & co. as macros whose compiler plugin ships only with
# Xcode. With just the Command Line Tools installed, pick the newest SDK that still
# type-checks a tiny SwiftUI file.

ARCH="${ARCH:-$(uname -m)}"
TARGET="$ARCH-apple-macos14.0"

pick_sdk() {
    local probe; probe="$(mktemp -d)/probe.swift"
    printf 'import SwiftUI\nstruct P: View { @State var x = 0; var body: some View { Text("\\(x)") } }\n' > "$probe"
    local candidates=("$(xcrun --show-sdk-path 2>/dev/null || true)")
    # shellcheck disable=SC2012  # SDK directory names are plain; ls keeps the version sort simple
    while IFS= read -r sdk; do candidates+=("$sdk"); done < <(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk 2>/dev/null | sort -t X -k 2 -V -r)
    for sdk in "${candidates[@]}"; do
        [ -d "$sdk" ] || continue
        if swiftc -typecheck -swift-version 5 -target "$TARGET" -sdk "$sdk" "$probe" >/dev/null 2>&1; then
            echo "$sdk"; return 0
        fi
    done
    return 1
}

# shellcheck disable=SC2034  # used by the scripts that source this file
SDK="$(pick_sdk)" || { echo "error: no usable macOS SDK found. Install Xcode or the Command Line Tools." >&2; exit 1; }
