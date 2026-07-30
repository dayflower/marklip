#!/bin/bash

# bundle-app.sh
# Creates the "Marklip Launcher" App Bundle from the Swift Package Manager
# executable, embeds the marklip CLI built from cli/, then signs it.
#
# Run from the repository root (the Makefile does).
#
# The CLI is shipped inside the bundle so that the app never depends on marklip
# being on PATH, and so that a single Homebrew cask can install both: the cask's
# `binary` stanza links Contents/Resources/bin/marklip into the Homebrew prefix.
#
# It must NOT go into Contents/MacOS: from there NSBundle resolves the enclosing
# .app, and marklip's notification backend then hangs forever instead of exiting.
# See docs/ISSUE.ja.md.
#
# Signing: defaults to ad-hoc (`-`). Release builds set CODESIGN_IDENTITY to a
# Developer ID Application identity, which also turns on the hardened runtime and
# a secure timestamp (both required by notarization). Pass SIGN_ID to sign local
# builds with a self-signed certificate instead of ad-hoc.

set -e

PRODUCT_NAME="marklip-launcher"
CLI_NAME="marklip"
PACKAGE_DIR="launcher"
BUILD_DIR="$PACKAGE_DIR/.build"
RELEASE_DIR="$BUILD_DIR/release"
BUNDLE_NAME="Marklip Launcher.app"
BUNDLE_PATH="$RELEASE_DIR/$BUNDLE_NAME"
CONTENTS_DIR="$BUNDLE_PATH/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
CLI_DIR="$RESOURCES_DIR/bin"
INFO_PLIST_SOURCE="$PACKAGE_DIR/Resources/Info.plist"
SIGN_ID="${SIGN_ID:--}"
CARGO_TARGET="${CARGO_TARGET:-aarch64-apple-darwin}"

VERSION="$(cargo metadata --no-deps --format-version 1 \
  | jq -r '.packages[] | select(.name == "marklip") | .version')"
if [ -z "$VERSION" ] || [ "$VERSION" = "null" ]; then
  echo "Error: could not read the workspace version from Cargo.toml" >&2
  exit 1
fi
echo "Building version $VERSION"

echo "Building $PRODUCT_NAME..."
swift build -c release --package-path "$PACKAGE_DIR"

echo "Building $CLI_NAME ($CARGO_TARGET)..."
cargo build --release --target "$CARGO_TARGET"

echo "Creating App Bundle structure..."
mkdir -p "$MACOS_DIR"
mkdir -p "$CLI_DIR"

echo "Copying executable..."
cp "$RELEASE_DIR/$PRODUCT_NAME" "$MACOS_DIR/$PRODUCT_NAME"
chmod +x "$MACOS_DIR/$PRODUCT_NAME"

echo "Embedding $CLI_NAME..."
cp "target/$CARGO_TARGET/release/$CLI_NAME" "$CLI_DIR/$CLI_NAME"
chmod +x "$CLI_DIR/$CLI_NAME"

echo "Copying Info.plist..."
cp "$INFO_PLIST_SOURCE" "$CONTENTS_DIR/Info.plist"

# The checked-in Info.plist holds a 0.0.0 placeholder; the workspace version in
# Cargo.toml is the single source of truth for the CLI and the app alike.
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$CONTENTS_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$CONTENTS_DIR/Info.plist"

echo "Compiling app icon (actool)..."
# The app icon is an Icon Composer document (launcher/icons/AppIcon.icon).
# Compile it into an Assets.car with actool and merge the icon keys actool emits
# into the bundle Info.plist. Requires a full Xcode (actool >= 26, Icon Composer
# support) — Command Line Tools alone will fail.
ACTOOL="$(xcrun --find actool)"
ICON_SRC="$PACKAGE_DIR/icons/AppIcon.icon"
ICON_TMP="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP"' EXIT
cp -R "$ICON_SRC" "$ICON_TMP/AppIcon.icon"
mkdir -p "$ICON_TMP/out"
PARTIAL_PLIST="$ICON_TMP/assetcatalog_generated_info.plist"

# Clear any stuck actool daemon that can silently produce nothing.
killall ibtoold >/dev/null 2>&1 || true

# Icon Composer (liquid glass) icons need a macOS 26 deployment target here; this
# is intentionally separate from the app's own (macOS 13) build target. With an
# older target actool emits no icon and still exits 0.
"$ACTOOL" "$ICON_TMP/AppIcon.icon" \
  --compile "$ICON_TMP/out" \
  --output-format human-readable-text \
  --notices --warnings --errors \
  --output-partial-info-plist "$PARTIAL_PLIST" \
  --app-icon AppIcon \
  --include-all-app-icons \
  --enable-on-demand-resources NO \
  --development-region en \
  --target-device mac \
  --minimum-deployment-target 26.0 \
  --platform macosx

if [ ! -f "$ICON_TMP/out/Assets.car" ]; then
  echo "Error: actool did not generate Assets.car (app icon would be missing)" >&2
  "$ACTOOL" --version || true
  exit 1
fi

cp "$ICON_TMP/out/Assets.car" "$RESOURCES_DIR/Assets.car"
/usr/libexec/PlistBuddy -c "Merge $PARTIAL_PLIST" "$CONTENTS_DIR/Info.plist"
# Ensure the icon-name key is present even if actool's partial plist omitted it.
/usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$CONTENTS_DIR/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$CONTENTS_DIR/Info.plist"

# Sign last, once Assets.car and the merged Info.plist are in place — codesign
# seals the bundle contents, so anything written afterwards invalidates it.
#
# The embedded CLI is signed first and separately: it is nested code, which
# signing the bundle does not cover, and notarization rejects any unsigned
# executable inside the bundle. `--deep` would handle this in one step but Apple
# deprecates it, so sign inside-out by hand.
#
# No entitlements are passed: the app only touches the pasteboard, posts local
# notifications, and spawns marklip via Process, none of which the hardened
# runtime gates. There is nothing to declare.
echo "Signing $CLI_NAME and the app bundle..."
if [ -n "${CODESIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp \
    --sign "$CODESIGN_IDENTITY" "$CLI_DIR/$CLI_NAME"
  codesign --force --options runtime --timestamp \
    --sign "$CODESIGN_IDENTITY" "$BUNDLE_PATH"
  echo "Signed with $CODESIGN_IDENTITY (hardened runtime)"
else
  codesign --force --sign "$SIGN_ID" "$CLI_DIR/$CLI_NAME"
  codesign --force --sign "$SIGN_ID" "$BUNDLE_PATH"
  echo "Signed with $SIGN_ID"
fi

echo "App Bundle created successfully at: $BUNDLE_PATH"
