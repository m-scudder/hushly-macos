#!/bin/bash
# Builds a DMG other people can open: signed with Developer ID and notarized by Apple.
#
#   scripts/release.sh             signed and notarized, ready to share
#   scripts/release.sh --unsigned  checks the build and packaging only; do not share it
#
# One-time setup: see "Release" in README.md.
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-hushly}"
OUT="build/release"
APP="$OUT/Hushly.app"
UNSIGNED=false
case "${1:-}" in
  "") ;;
  --unsigned) UNSIGNED=true ;;
  *) echo "Usage: scripts/release.sh [--unsigned]" >&2; exit 2 ;;
esac
fail() { echo "error: $*" >&2; exit 1; }

if $UNSIGNED; then
  IDENTITY="-"
  TIMESTAMP="--timestamp=none"
else
  IDENTITY="${DEVELOPER_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
  [ -n "$IDENTITY" ] || fail "no Developer ID Application certificate in the Keychain. See README.md."
  xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 ||
    fail "notarization login '$PROFILE' does not work. See README.md."
  [ -z "$(git status --porcelain)" ] || fail "uncommitted changes. Commit first so the release matches the repo."
  TIMESTAMP="--timestamp"
fi

rm -rf "$OUT"
mkdir -p "$OUT/dmg"
xcodegen generate -q

echo "Building (Apple silicon and Intel)..."
xcodebuild -project Hushly.xcodeproj -scheme Hushly -configuration Release \
  -derivedDataPath build/DerivedData -destination 'generic/platform=macOS' \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="-" \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO -quiet clean build
ditto build/DerivedData/Build/Products/Release/Hushly.app "$APP"

codesign --force --options runtime "$TIMESTAMP" --entitlements Hushly/Hushly.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict --deep "$APP"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
$UNSIGNED && DMG="$OUT/Hushly-$VERSION-unsigned.dmg" || DMG="$OUT/Hushly-$VERSION.dmg"

# notarytool can exit 0 for a rejected upload, so check the status it reports.
notarize() {
  local result
  result=$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1) || { echo "$result" >&2; fail "notarization failed"; }
  echo "$result" | grep -q "status: Accepted" || { echo "$result" >&2; fail "Apple did not accept $1"; }
}

if ! $UNSIGNED; then
  # Staple the app too, so it opens offline after being copied out of the DMG.
  echo "Notarizing the app..."
  ditto -c -k --keepParent "$APP" "$OUT/Hushly.zip"
  notarize "$OUT/Hushly.zip"
  rm "$OUT/Hushly.zip"
  xcrun stapler staple -q "$APP"
fi

ditto "$APP" "$OUT/dmg/Hushly.app"
ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -quiet -volname Hushly -srcfolder "$OUT/dmg" -format UDZO "$DMG"
rm -rf "$OUT/dmg"

if ! $UNSIGNED; then
  echo "Notarizing the DMG..."
  codesign --timestamp --sign "$IDENTITY" "$DMG"
  notarize "$DMG"
  xcrun stapler staple -q "$DMG"
  spctl --assess --type open --context context:primary-signature "$DMG"
fi

echo "Created $DMG"
shasum -a 256 "$DMG"
