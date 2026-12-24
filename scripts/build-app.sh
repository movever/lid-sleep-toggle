#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="LidSleepToggle"
BUNDLE_ID="com.movever.LidSleepToggle"
DISPLAY_NAME="合盖不睡眠"
VERSION="1.0.0"
BUILD_NUMBER="1"

INSTALL_APP=false
for arg in "$@"; do
    case "$arg" in
        --install)
            INSTALL_APP=true
            ;;
        -h|--help)
            cat <<'USAGE'
Usage: ./scripts/build-app.sh [--install]

Builds a release macOS .app bundle at dist/LidSleepToggle.app and ad-hoc signs it.
Options:
  --install   Copy dist/LidSleepToggle.app into /Applications/LidSleepToggle.app
USAGE
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

cd "$ROOT_DIR"

SWIFT_ARCH_ARGS=()
if [[ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" == "1" ]]; then
    SWIFT_ARCH_ARGS=(--arch arm64)
fi

echo "==> Building release binary with SwiftPM..."
swift build -c release "${SWIFT_ARCH_ARGS[@]}"

BIN_DIR="$(swift build -c release "${SWIFT_ARCH_ARGS[@]}" --show-bin-path)"
BINARY_PATH="${BIN_DIR}/${APP_NAME}"
if [[ ! -x "$BINARY_PATH" ]]; then
    echo "Error: built binary not found at $BINARY_PATH" >&2
    exit 1
fi

DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BINARY_PATH" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

ICON_PLIST_ENTRY=""
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

ICONSET_DIR="${TMP_DIR}/AppIcon.iconset"
if [[ -f "${ROOT_DIR}/scripts/generate-icon.swift" ]] && command -v iconutil >/dev/null 2>&1; then
    echo "==> Generating AppIcon.icns..."
    if swift "${ROOT_DIR}/scripts/generate-icon.swift" "$ICONSET_DIR" && /usr/bin/iconutil -c icns "$ICONSET_DIR" -o "${RESOURCES_DIR}/AppIcon.icns"; then
        ICON_PLIST_ENTRY="    <key>CFBundleIconFile</key>
    <string>AppIcon</string>"
    else
        echo "Warning: icon generation failed; continuing without custom AppIcon.icns." >&2
    fi
fi

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
${ICON_PLIST_ENTRY}
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

echo "==> Ad-hoc signing ${APP_BUNDLE}..."
/usr/bin/codesign --force --deep --sign - "$APP_BUNDLE"
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

echo "==> Built successfully: ${APP_BUNDLE}"

if [[ "$INSTALL_APP" == true ]]; then
    TARGET_APP="/Applications/${APP_NAME}.app"
    echo "==> Installing to ${TARGET_APP}..."
    rm -rf "$TARGET_APP"
    /usr/bin/ditto "$APP_BUNDLE" "$TARGET_APP"
    echo "==> Installed: ${TARGET_APP}"
fi
