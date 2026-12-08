#!/usr/bin/env bash
# Build the macOS 15 fork without upstream publishing or notarization credentials.
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel)"
cd "$ROOT"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
VERSION="$(sed -nE 's/^MARKETING_VERSION *= *([^ ]+).*/\1/p' Version.xcconfig)"
COMMIT="$(git rev-parse HEAD)"
BUILD="$(git rev-list --count HEAD)"
OUT="${1:-$ROOT/build/macos15-release}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
APP="$OUT/Redlamp.app"
DMG="$OUT/Redlamp-$VERSION-macos15-arm64.dmg"
PRODUCTS="$ROOT/build/DerivedData/Build/Products/Release"

if [ -e "$APP" ] || [ -e "$DMG" ]; then
    echo "error: $OUT already holds an app or disk image; choose a different output directory" >&2
    exit 1
fi

for scheme in Redlamp redlamp; do
    if [ "$scheme" = Redlamp ]; then
        LOG="$OUT/build-app.log"
    else
        LOG="$OUT/build-cli.log"
    fi
    echo "==> Building $scheme (Release, macOS 15, Apple Silicon)"
    if ! xcodebuild build \
        -workspace Redlamp.xcworkspace \
        -scheme "$scheme" \
        -configuration Release \
        -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath "$ROOT/build/DerivedData" \
        -disableAutomaticPackageResolution \
        -onlyUsePackageVersionsFromResolvedFile \
        MACOSX_DEPLOYMENT_TARGET=15.0 \
        CURRENT_PROJECT_VERSION="$BUILD" \
        REDLAMP_COMMIT="${COMMIT:0:12}" \
        REDLAMP_DISTRIBUTION=macos15-unofficial \
        REDLAMP_UPDATE_FEED= \
        REDLAMP_FUNCTION_BODY_TYPE_CHECK_LIMIT=20000 \
        REDLAMP_EXPRESSION_TYPE_CHECK_LIMIT=15000 \
        CODE_SIGN_STYLE=Manual \
        CODE_SIGN_IDENTITY=- \
        DEVELOPMENT_TEAM= >"$LOG" 2>&1; then
        tail -n 60 "$LOG"
        exit 1
    fi
done

echo "==> Assembling Redlamp.app"
ditto "$PRODUCTS/Redlamp.app" "$APP"
mkdir -p "$APP/Contents/Helpers"
ditto "$PRODUCTS/redlamp" "$APP/Contents/Helpers/redlamp"
cp LICENSE "$APP/Contents/Resources/Redlamp-MPL-2.0.txt"
cat >"$APP/Contents/Resources/Source Code.txt" <<EOF
Redlamp: unofficial macOS 15 compatibility fork

Source code for this build:
https://github.com/Zen7q/redlamp-macos15/tree/$COMMIT

Original project:
https://github.com/pdcgomes/redlamp

The original MPL-2.0 license is included in Redlamp-MPL-2.0.txt.
The source repository retains the original license and acknowledgements.

This Apple Silicon Release build is ad-hoc signed, not Developer ID signed
or notarized by Apple. The upstream automatic-update feed is disabled.
EOF
codesign --force --sign - --timestamp=none "$APP/Contents/Helpers/redlamp"
codesign --force --sign - --timestamp=none \
    --preserve-metadata=entitlements,requirements,flags "$APP"
codesign --verify --deep --strict "$APP"
[ "$(lipo -archs "$APP/Contents/MacOS/Redlamp")" = arm64 ]
[ "$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")" = 15.0 ]
[ -z "$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$APP/Contents/Info.plist")" ]
cmp LICENSE "$APP/Contents/Resources/Redlamp-MPL-2.0.txt"

CLI_OUTPUT="$("$APP/Contents/Helpers/redlamp" 2>&1)" || true
if ! grep -q 'usage: redlamp' <<<"$CLI_OUTPUT"; then
    echo "error: the bundled command-line tool did not print its usage" >&2
    echo "$CLI_OUTPUT" >&2
    exit 1
fi

echo "==> Making and checking the disk image"
mkdir -p "$OUT/tmp"
export TMPDIR="$OUT/tmp"
bash scripts/release-dmg.sh "$APP" "$DMG"
bash scripts/check-release-dmg.sh "$DMG"
hdiutil verify "$DMG"
shasum -a 256 "$DMG" | sed "s|$OUT/||" >"$DMG.sha256"
echo "==> Ready: $DMG"
echo "==> SHA-256: $(cat "$DMG.sha256")"
echo "==> This build is ad-hoc signed and is not notarized by Apple."
