#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="ImageCompare"
APP_BUNDLE="${SCRIPT_DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RES_DIR="${CONTENTS}/Resources"
BUILD_TMP="${SCRIPT_DIR}/.build-tmp"

rm -rf "${APP_BUNDLE}" "${BUILD_TMP}"
mkdir -p "${MACOS_DIR}" "${RES_DIR}" "${BUILD_TMP}/AppIcon.iconset"

echo "Compiling ${APP_NAME}..."
swiftc \
    -O \
    -parse-as-library \
    -framework SwiftUI \
    -framework AppKit \
    -framework ImageIO \
    -framework UniformTypeIdentifiers \
    -o "${MACOS_DIR}/${APP_NAME}" \
    "${SCRIPT_DIR}/Sources/Models.swift" \
    "${SCRIPT_DIR}/Sources/AppState.swift" \
    "${SCRIPT_DIR}/Sources/CompareCanvas.swift" \
    "${SCRIPT_DIR}/Sources/ContentView.swift" \
    "${SCRIPT_DIR}/Sources/ImageCompareApp.swift"

cp "${SCRIPT_DIR}/Info.plist" "${CONTENTS}/Info.plist"

echo "Generating AppIcon.icns..."
swift "${SCRIPT_DIR}/make_icon.swift" "${BUILD_TMP}/icon_1024.png"
for sz in 16 32 128 256 512; do
    sips -z "${sz}" "${sz}" "${BUILD_TMP}/icon_1024.png" --out "${BUILD_TMP}/AppIcon.iconset/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz * 2))
    sips -z "${sz2}" "${sz2}" "${BUILD_TMP}/icon_1024.png" --out "${BUILD_TMP}/AppIcon.iconset/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "${BUILD_TMP}/AppIcon.iconset" -o "${RES_DIR}/AppIcon.icns"

rm -rf "${BUILD_TMP}"

echo "Ad-hoc signing ${APP_BUNDLE}..."
codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true

echo "Built: ${APP_BUNDLE}"
