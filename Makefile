# Shortcuts for the scripts in Scripts/. Run `make help` for the list.
.PHONY: help build install test lint package screenshots clean

help:
	@echo "make build        build build/HyperStats.app"
	@echo "make install      build, copy to /Applications and launch"
	@echo "make test         run the tests"
	@echo "make lint         run SwiftLint (brew install swiftlint)"
	@echo "make package      build a universal app and package dist/HyperStats.dmg and .zip"
	@echo "make screenshots  re-render the README screenshots from the demo account"
	@echo "make clean        remove build/ and dist/"

build:
	Scripts/build-app.sh

install:
	Scripts/build-app.sh --install

test:
	Scripts/test.sh

lint:
	@command -v swiftlint >/dev/null || { echo "SwiftLint is not installed. Install it with: brew install swiftlint"; exit 1; }
	swiftlint lint --strict

package:
	ARCHS="arm64 x86_64" Scripts/build-app.sh
	Scripts/package.sh

screenshots:
	Scripts/make-screenshots.sh

clean:
	rm -rf build dist
