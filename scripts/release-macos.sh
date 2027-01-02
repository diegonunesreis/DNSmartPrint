#!/bin/bash
set -euo pipefail

if [[ $# -ne 1 || ! "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Uso: $0 <versão, por exemplo 1.2.3>" >&2
    exit 64
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$1"
BUILD_NUMBER="${GITHUB_RUN_NUMBER:-1}"
OUTPUT_DIR="${RELEASE_OUTPUT_DIR:-$ROOT_DIR/dist}"
ZIP_NAME="DNSmartPrint-${VERSION}-arm64.zip"
BUILD_INFO="$OUTPUT_DIR/DNSmartPrint-${VERSION}-build-info.txt"
TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/dnsmarthome-release.XXXXXX")"
DERIVED_DATA="$TEMP_DIR/DerivedData"
APP_PATH="$DERIVED_DATA/Build/Products/Release/DNSmartPrint.app"

cleanup() {
    rm -rf "$TEMP_DIR"
}
trap cleanup EXIT

if [[ -n "$(git -C "$ROOT_DIR" status --porcelain)" ]]; then
    echo "O release precisa partir de uma árvore Git limpa e commitada." >&2
    exit 65
fi

ACTUAL_XCODE_VERSION="$(xcodebuild -version | awk 'NR == 1 { print $2 }')"
if [[ "$ACTUAL_XCODE_VERSION" != "26.6" ]]; then
    echo "Use Xcode 26.6 para releases reproduzíveis (selecionado: $ACTUAL_XCODE_VERSION)." >&2
    exit 69
fi

# Signing is mandatory for distributable updates. Never print the private key.
UPDATE_PUBLIC_KEY="$(xcrun swift "$ROOT_DIR/scripts/update-signing.swift" --public-key)"
mkdir -p "$OUTPUT_DIR"
echo "==> Build macOS arm64 sem assinatura"
xcodebuild \
    -project "$ROOT_DIR/DNSmartPrint.xcodeproj" \
    -scheme DNSmartPrint \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$DERIVED_DATA" \
    build \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGN_IDENTITY=- \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=YES \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

if [[ ! -d "$APP_PATH" ]]; then
    echo "O build não produziu DNSmartPrint.app." >&2
    exit 1
fi
lipo -verify_arch arm64 "$APP_PATH/Contents/MacOS/DNSmartPrint"
lipo -verify_arch arm64 "$APP_PATH/Contents/Frameworks/libzpl.dylib"

# Pin the verification key in the application before packaging.
/usr/libexec/PlistBuddy -c "Add :UpdatePublicKey string $UPDATE_PUBLIC_KEY" "$APP_PATH/Contents/Info.plist"
echo "==> Empacotar e gerar checksum"
ditto -c -k --keepParent "$APP_PATH" "$OUTPUT_DIR/$ZIP_NAME"
unzip -t "$OUTPUT_DIR/$ZIP_NAME"
xcrun swift "$ROOT_DIR/scripts/update-signing.swift" --sign "$OUTPUT_DIR/$ZIP_NAME"
shasum -a 256 "$OUTPUT_DIR/$ZIP_NAME" > "$OUTPUT_DIR/$ZIP_NAME.sha256"
cp "$ROOT_DIR/THIRD_PARTY_NOTICES.md" "$OUTPUT_DIR/DNSmartPrint-${VERSION}-third-party-notices.md"
{
    xcodebuild -version
    printf 'macOS: %s\n' "$(sw_vers -productVersion)"
    printf 'Architecture target: arm64\n'
    printf 'Code signing: disabled\n'
    printf 'Version: %s (%s)\n' "$VERSION" "$BUILD_NUMBER"
    printf 'Commit: %s\n' "$(git -C "$ROOT_DIR" rev-parse HEAD)"
} > "$BUILD_INFO"

echo "Pronto: $OUTPUT_DIR/$ZIP_NAME"
