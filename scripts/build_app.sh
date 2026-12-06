#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DeskTag"
BUILD_CONFIG="${1:-release}"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"

echo "Building ${APP_NAME} (${BUILD_CONFIG})..."
cd "${ROOT_DIR}"
swift build -c "${BUILD_CONFIG}"

BIN_PATH="$(swift build -c "${BUILD_CONFIG}" --show-bin-path)/${APP_NAME}"

echo "Packaging ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"

# Sign with a local persistent certificate if available (keeps macOS Accessibility
# permissions across rebuilds); otherwise fall back to ad-hoc signing.
SIGN_IDENTITY="${DESKTAG_SIGN_IDENTITY:-DeskTag Local Dev}"
if security find-identity -v -p codesigning | grep -q "\"${SIGN_IDENTITY}\""; then
    echo "Signing with certificate: ${SIGN_IDENTITY}"
    codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"
else
    echo "Signing ad-hoc (create a '${SIGN_IDENTITY}' Code Signing cert to keep Accessibility across rebuilds)"
    codesign --force --deep --sign - "${APP_BUNDLE}" 2>/dev/null || true
fi

echo "Built: ${APP_BUNDLE}"
