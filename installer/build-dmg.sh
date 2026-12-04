#!/usr/bin/env bash
set -euo pipefail

VERSION="${1:-1.0.0}"
APP_NAME="HyperRPC"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="${ROOT_DIR}/build/${APP_NAME}.app"
OUT_DIR="${ROOT_DIR}/installer/output"
DMG_NAME="${APP_NAME}-${VERSION}-macOS-Universal.dmg"
DMG_PATH="${OUT_DIR}/${DMG_NAME}"

if [[ ! -d "${APP_PATH}" ]]; then
    echo "Error: ${APP_PATH} not found. Run 'make app' first." >&2
    exit 1
fi

mkdir -p "${OUT_DIR}"
STAGING_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGING_DIR}"' EXIT

cp -R "${APP_PATH}" "${STAGING_DIR}/"
ln -s /Applications "${STAGING_DIR}/Applications"

rm -f "${DMG_PATH}"
hdiutil create \
    -volname "${APP_NAME} ${VERSION}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"

echo "Created installer DMG: ${DMG_PATH}"
