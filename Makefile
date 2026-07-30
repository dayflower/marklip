# Makefile for the marklip monorepo (Rust CLI in cli/, macOS app in launcher/)

PRODUCT_NAME = marklip-launcher
BUNDLE_NAME = Marklip Launcher.app
PACKAGE_DIR = launcher
BUILD_DIR = $(PACKAGE_DIR)/.build
RELEASE_DIR = $(BUILD_DIR)/release
BUNDLE_PATH = $(RELEASE_DIR)/$(BUNDLE_NAME)
INSTALL_DIR = $(HOME)/Applications

CARGO_TARGET = aarch64-apple-darwin

SWIFT_FORMAT = xcrun swift-format
SWIFT_SOURCES = $(PACKAGE_DIR)/Sources $(PACKAGE_DIR)/Package.swift

.PHONY: build build-cli notarize clean install uninstall run debug check check-rust check-swift fix

# Builds the CLI and the app, embeds the former in the latter. Signs ad-hoc by
# default; set CODESIGN_IDENTITY (Developer ID, as CI does) or SIGN_ID
# (self-signed) to sign with a real identity instead.
build:
	./$(PACKAGE_DIR)/Scripts/bundle-app.sh

# The CLI on its own, for iterating without rebuilding the bundle.
build-cli:
	cargo build --release --target $(CARGO_TARGET)

# Notarize and staple the built bundle (needs NOTARY_* env; see the script).
# Sign with a Developer ID first: CODESIGN_IDENTITY=<id> make build
notarize: build
	./$(PACKAGE_DIR)/Scripts/notarize-app.sh

clean:
	cargo clean
	swift package --package-path $(PACKAGE_DIR) clean
	rm -rf "$(BUNDLE_PATH)"

install: build
	mkdir -p $(INSTALL_DIR)
	rm -rf "$(INSTALL_DIR)/$(BUNDLE_NAME)"
	cp -R "$(BUNDLE_PATH)" "$(INSTALL_DIR)/"

uninstall:
	rm -rf "$(INSTALL_DIR)/$(BUNDLE_NAME)"

run: build
	open "$(BUNDLE_PATH)"

# Runs the app straight from the SwiftPM build directory, without a bundle. The
# embedded CLI is absent there, so the launcher falls back to marklip on PATH.
debug:
	swift build --package-path $(PACKAGE_DIR)
	$(BUILD_DIR)/debug/$(PRODUCT_NAME)

check: check-rust check-swift

check-rust:
	cargo fmt --all --check
	cargo clippy --all-targets -- -D warnings

check-swift:
	$(SWIFT_FORMAT) lint --strict --recursive $(SWIFT_SOURCES)

fix:
	cargo fmt --all
	$(SWIFT_FORMAT) format --in-place --recursive $(SWIFT_SOURCES)
