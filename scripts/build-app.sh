#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="LidSleepToggle"
BUNDLE_ID="com.movever.LidSleepToggle"
DISPLAY_NAME="合盖不睡眠"
VERSION="1.0.0"

if [[ "$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" == "1" ]]; then
    DEFAULT_ARCH="arm64"
else
    DEFAULT_ARCH="x86_64"
fi

ARCH="$DEFAULT_ARCH"
INSTALL_APP=false

usage() {
    cat <<USAGE
Usage: ./scripts/build-app.sh [options]

Builds a release macOS .app bundle at dist/LidSleepToggle.app and ad-hoc signs it.

Options:
  --arch <arch>        Target architecture: arm64, x86_64, or universal
                       (default: host native, currently ${DEFAULT_ARCH})
  --version <semver>   App version for CFBundleShortVersionString and CFBundleVersion
                       (default: 1.0.0)
  --install            Copy dist/LidSleepToggle.app into /Applications/LidSleepToggle.app
  -h, --help           Show this help message
USAGE
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --arch)
            if [[ $# -lt 2 ]]; then
                echo "Error: --arch requires a value (arm64|x86_64|universal)" >&2
                exit 1
            fi
            ARCH="$2"
            shift 2
            ;;
        --arch=*)
            ARCH="${1#--arch=}"
            shift
            ;;
        --version)
            if [[ $# -lt 2 ]]; then
                echo "Error: --version requires a semver value (e.g. 1.0.0)" >&2
                exit 1
            fi
            VERSION="$2"
            shift 2
            ;;
        --version=*)
            VERSION="${1#--version=}"
            shift
            ;;
        --install)
            INSTALL_APP=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

case "$ARCH" in
    arm64|x86_64|universal)
        ;;
    *)
        echo "Error: invalid --arch '${ARCH}'. Expected arm64, x86_64, or universal." >&2
        exit 1
        ;;
esac

VERSION="${VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]]; then
    echo "Error: invalid --version '${VERSION}'. Expected semantic version like 1.0.0." >&2
    exit 1
fi

cd "$ROOT_DIR"

build_single_arch() {
    local target_arch="$1"
    echo "==> Building release binary with SwiftPM (${target_arch})..." >&2
    swift build -c release --arch "$target_arch" >&2

    local bin_dir
    bin_dir="$(swift build -c release --arch "$target_arch" --show-bin-path)"
    local bin_path="${bin_dir}/${APP_NAME}"
    if [[ ! -x "$bin_path" ]]; then
        echo "Error: built binary not found at ${bin_path}" >&2
        exit 1
    fi
    printf '%s\n' "$bin_path"
}

DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

if [[ "$ARCH" == "universal" ]]; then
    ARM64_BIN="$(build_single_arch arm64)"
    X86_64_BIN="$(build_single_arch x86_64)"
    echo "==> Combining arm64 and x86_64 binaries with lipo..."
    /usr/bin/lipo -create -output "${MACOS_DIR}/${APP_NAME}" "$ARM64_BIN" "$X86_64_BIN"
else
    SINGLE_BIN="$(build_single_arch "$ARCH")"
    cp "$SINGLE_BIN" "${MACOS_DIR}/${APP_NAME}"
fi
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
    <string>${VERSION}</string>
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

echo "==> Built successfully: ${APP_BUNDLE} (version ${VERSION}, arch ${ARCH})"

if [[ "$INSTALL_APP" == true ]]; then
    TARGET_APP="/Applications/${APP_NAME}.app"
    echo "==> Installing to ${TARGET_APP}..."
    rm -rf "$TARGET_APP"
    /usr/bin/ditto "$APP_BUNDLE" "$TARGET_APP"
    echo "==> Installed: ${TARGET_APP}"
fi
