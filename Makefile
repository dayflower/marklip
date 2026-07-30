# Makefile for marklip-launcher

PRODUCT_NAME = marklip-launcher
BUNDLE_NAME = Marklip Launcher.app
BUILD_DIR = .build
RELEASE_DIR = $(BUILD_DIR)/release
BUNDLE_PATH = $(RELEASE_DIR)/$(BUNDLE_NAME)
INSTALL_DIR = $(HOME)/Applications

SWIFT_FORMAT = xcrun swift-format
SWIFT_SOURCES = Sources Package.swift

.PHONY: build notarize clean install uninstall run debug check fix

# Signs ad-hoc by default; set CODESIGN_IDENTITY (Developer ID, as CI does) or
# SIGN_ID (self-signed) to sign with a real identity instead.
build:
	./Scripts/bundle-app.sh

# Notarize and staple the built bundle (needs NOTARY_* env; see the script).
# Sign with a Developer ID first: CODESIGN_IDENTITY=<id> make build
notarize: build
	./Scripts/notarize-app.sh

clean:
	swift package clean
	rm -rf "$(BUNDLE_PATH)"

install: build
	mkdir -p $(INSTALL_DIR)
	rm -rf "$(INSTALL_DIR)/$(BUNDLE_NAME)"
	cp -R "$(BUNDLE_PATH)" "$(INSTALL_DIR)/"

uninstall:
	rm -rf "$(INSTALL_DIR)/$(BUNDLE_NAME)"

run: build
	open "$(BUNDLE_PATH)"

debug:
	swift build
	$(BUILD_DIR)/debug/$(PRODUCT_NAME)

check:
	$(SWIFT_FORMAT) lint --strict --recursive $(SWIFT_SOURCES)

fix:
	$(SWIFT_FORMAT) format --in-place --recursive $(SWIFT_SOURCES)
