#!/bin/bash

# notarize-app.sh
# Submits the built App Bundle to Apple's notary service and staples the
# resulting ticket into the bundle, so Gatekeeper accepts it on machines that
# have never seen the app and without network access.
#
# The app must already be signed with a Developer ID identity and the hardened
# runtime — run launcher/Scripts/bundle-app.sh with CODESIGN_IDENTITY set first.
# Run from the repository root (the Makefile does).
#
# Credentials come from an App Store Connect API key:
#   NOTARY_KEY_ID     Key ID of the key
#   NOTARY_ISSUER_ID  Issuer ID of the team
#   NOTARY_KEY_PATH   Path to the AuthKey_*.p8 private key

set -euo pipefail

BUNDLE_PATH="launcher/.build/release/Marklip Launcher.app"

: "${NOTARY_KEY_ID:?NOTARY_KEY_ID is required}"
: "${NOTARY_ISSUER_ID:?NOTARY_ISSUER_ID is required}"
: "${NOTARY_KEY_PATH:?NOTARY_KEY_PATH is required}"

if [ ! -d "$BUNDLE_PATH" ]; then
  echo "Error: $BUNDLE_PATH not found; run 'make build' first" >&2
  exit 1
fi

# notarytool only accepts zip/pkg/dmg, so submit a throwaway archive. The ticket
# it issues is stapled to the .app itself afterwards, which means any archive
# built for distribution has to be created after this script runs.
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
ditto -c -k --sequesterRsrc --keepParent "$BUNDLE_PATH" "$TMP_DIR/marklip-launcher.zip"

# --wait exits non-zero unless the submission comes back Accepted. It prints the
# submission id, so `xcrun notarytool log <id> --key ...` explains a rejection.
echo "Submitting to the notary service..."
xcrun notarytool submit "$TMP_DIR/marklip-launcher.zip" \
  --key "$NOTARY_KEY_PATH" \
  --key-id "$NOTARY_KEY_ID" \
  --issuer "$NOTARY_ISSUER_ID" \
  --wait

echo "Stapling the ticket..."
xcrun stapler staple "$BUNDLE_PATH"
xcrun stapler validate "$BUNDLE_PATH"
# Confirm Gatekeeper would let the app run from the stapled ticket alone.
spctl --assess --type execute --verbose=4 "$BUNDLE_PATH"

echo "Notarized: $BUNDLE_PATH"
