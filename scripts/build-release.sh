#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="LidSleepToggle"
VERSION="1.0.0"

usage() {
    cat <<'USAGE'
Usage: ./scripts/build-release.sh [version]

Builds a Universal (arm64 + x86_64) LidSleepToggle.app bundle and packages
release artifacts into dist/:
  - dist/LidSleepToggle-v<version>-universal.dmg
  - dist/LidSleepToggle-v<version>-universal.zip
  - dist/LidSleepToggle-v<version>-SHA256SUMS.txt

Arguments:
  version   Release version (optional, default: 1.0.0; optional leading 'v' is stripped)
USAGE
}

if [[ $# -gt 1 ]]; then
    echo "Error: expected at most one argument [version]." >&2
    usage >&2
    exit 1
fi

if [[ $# -eq 1 ]]; then
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        *)
            VERSION="$1"
            ;;
    esac
fi

VERSION="${VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]]; then
    echo "Error: invalid version '${VERSION}'. Expected semantic version like 1.0.0." >&2
    exit 1
fi

cd "$ROOT_DIR"

echo "==> Building Universal app bundle for v${VERSION}..."
"${ROOT_DIR}/scripts/build-app.sh" --arch universal --version "$VERSION"

DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
EXECUTABLE_PATH="${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

DMG_NAME="${APP_NAME}-v${VERSION}-universal.dmg"
ZIP_NAME="${APP_NAME}-v${VERSION}-universal.zip"
CHECKSUMS_NAME="${APP_NAME}-v${VERSION}-SHA256SUMS.txt"

DMG_PATH="${DIST_DIR}/${DMG_NAME}"
ZIP_PATH="${DIST_DIR}/${ZIP_NAME}"
CHECKSUMS_PATH="${DIST_DIR}/${CHECKSUMS_NAME}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

DMG_STAGING_DIR="${TMP_DIR}/dmg-staging"
mkdir -p "$DMG_STAGING_DIR"

echo "==> Staging DMG contents..."
/usr/bin/ditto "$APP_BUNDLE" "${DMG_STAGING_DIR}/${APP_NAME}.app"
ln -s /Applications "${DMG_STAGING_DIR}/Applications"

echo "==> Creating ${DMG_NAME}..."
rm -f "$DMG_PATH"
/usr/bin/hdiutil create \
    -volname "${APP_NAME} ${VERSION}" \
    -srcfolder "$DMG_STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

echo "==> Creating ${ZIP_NAME}..."
rm -f "$ZIP_PATH"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "==> Writing ${CHECKSUMS_NAME}..."
(
    cd "$DIST_DIR"
    /usr/bin/shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > "$CHECKSUMS_NAME"
)

echo "==> Binary architectures:"
/usr/bin/lipo -info "$EXECUTABLE_PATH"

echo "==> Release artifacts:"
ls -lh "$DMG_PATH" "$ZIP_PATH" "$CHECKSUMS_PATH"
echo "==> SHA256SUMS:"
cat "$CHECKSUMS_PATH"
