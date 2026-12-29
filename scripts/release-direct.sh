#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

TEMPLATE_PATH="$ROOT_DIR/Packaging/homebrew/winpath.rb.template"
RELEASE_DIR="$ROOT_DIR/.build/release"
DERIVED_DATA="$ROOT_DIR/.build/DerivedData"

VERSION=""
SHA256=""
OUTPUT_PATH=""
TAP_DIR=""
PUBLISH=false
RENDER_CASK_ONLY=false

usage() {
  cat <<'EOF'
Usage: scripts/release-direct.sh [options]

Builds a universal (arm64 + x86_64) WinPath-Direct release, signs it with your
Developer ID Application certificate (Hardened Runtime + timestamp), packages a
.dmg, notarizes and staples it with Apple, computes SHA-256, and renders the
Homebrew Cask formula for sonnyphamcodelink/homebrew-tap.

Options:
  --version <ver>        Release version (default: MARKETING_VERSION from project.yml)
  --publish              Upload the notarized .dmg to GitHub Releases via `gh`
  --tap-dir <path>       Copy rendered Casks/winpath.rb into a local homebrew-tap checkout
  --render-cask-only     Only render Casks/winpath.rb (requires --version and --sha256)
  --sha256 <hex>         SHA-256 checksum (used with --render-cask-only)
  --output <path>        Output path for rendered Cask (used with --render-cask-only)
  -h, --help             Show this help message

Environment variables (can also be placed in gitignored .env.release.local):
  DEVELOPER_ID_IDENTITY  e.g. "Developer ID Application: Son Pham (YOUR_TEAM_ID)"
  NOTARY_PROFILE         Keychain profile created via `xcrun notarytool store-credentials`
  HOMEBREW_TAP_DIR       Optional default path for --tap-dir

See docs/RELEASING.md for full one-time setup instructions.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      VERSION="${2:-}"
      shift 2
      ;;
    --sha256)
      SHA256="${2:-}"
      shift 2
      ;;
    --output)
      OUTPUT_PATH="${2:-}"
      shift 2
      ;;
    --tap-dir)
      TAP_DIR="${2:-}"
      shift 2
      ;;
    --publish)
      PUBLISH=true
      shift
      ;;
    --render-cask-only)
      RENDER_CASK_ONLY=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

render_cask() {
  local version="$1"
  local sha="$2"
  local dest="$3"

  if [[ ! -f "$TEMPLATE_PATH" ]]; then
    echo "Error: Homebrew Cask template not found at $TEMPLATE_PATH" >&2
    exit 1
  fi

  mkdir -p "$(dirname "$dest")"
  sed \
    -e "s/__VERSION__/${version}/g" \
    -e "s/__SHA256__/${sha}/g" \
    "$TEMPLATE_PATH" > "$dest"
}

if [[ "$RENDER_CASK_ONLY" == true ]]; then
  if [[ -z "$VERSION" || -z "$SHA256" ]]; then
    echo "Error: --render-cask-only requires both --version and --sha256." >&2
    exit 1
  fi
  dest="${OUTPUT_PATH:-$RELEASE_DIR/Casks/winpath.rb}"
  render_cask "$VERSION" "$SHA256" "$dest"
  echo "Rendered Homebrew Cask to $dest"
  exit 0
fi

# Load optional local release configuration (gitignored)
if [[ -f "$ROOT_DIR/.env.release.local" ]]; then
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env.release.local"
fi

TAP_DIR="${TAP_DIR:-${HOMEBREW_TAP_DIR:-}}"

if [[ -z "${DEVELOPER_ID_IDENTITY:-}" ]]; then
  echo "Error: DEVELOPER_ID_IDENTITY is not set." >&2
  echo "Set it in the environment or .env.release.local (see docs/RELEASING.md)." >&2
  exit 1
fi

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "Error: NOTARY_PROFILE is not set." >&2
  echo "Create a profile with 'xcrun notarytool store-credentials' and set NOTARY_PROFILE (see docs/RELEASING.md)." >&2
  exit 1
fi

if [[ -z "$VERSION" ]]; then
  VERSION="$(awk -F'"' '/MARKETING_VERSION:/ { print $2; exit }' "$ROOT_DIR/project.yml")"
fi

if [[ -z "$VERSION" ]]; then
  echo "Error: Could not determine MARKETING_VERSION from project.yml; pass --version." >&2
  exit 1
fi

ARCHIVE_PATH="$RELEASE_DIR/WinPath-Direct-${VERSION}.xcarchive"
DMG_STAGE="$RELEASE_DIR/dmg-stage"
DMG_PATH="$RELEASE_DIR/WinPath-${VERSION}.dmg"
CASK_OUT="$RELEASE_DIR/Casks/winpath.rb"

echo "==> Preparing WinPath-Direct v${VERSION} release"
rm -rf "$ARCHIVE_PATH" "$DMG_STAGE" "$DMG_PATH"
mkdir -p "$RELEASE_DIR" "$DMG_STAGE"

echo "==> Generating Xcode project"
xcodegen generate

echo "==> Archiving universal WinPath-Direct (arm64 + x86_64)"
xcodebuild \
  -project WinPath.xcodeproj \
  -scheme WinPath-Direct \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$DERIVED_DATA" \
  -archivePath "$ARCHIVE_PATH" \
  -skipPackagePluginValidation \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  ENABLE_HARDENED_RUNTIME=YES \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$DEVELOPER_ID_IDENTITY" \
  OTHER_CODE_SIGN_FLAGS="--timestamp" \
  archive

APP_SRC="$ARCHIVE_PATH/Products/Applications/WinPath.app"
APP_DST="$DMG_STAGE/WinPath.app"

if [[ ! -d "$APP_SRC" ]]; then
  echo "Error: Archived app not found at $APP_SRC" >&2
  exit 1
fi

ditto "$APP_SRC" "$APP_DST"

echo "==> Signing nested bundles inside-out with Developer ID + Hardened Runtime"
if [[ -d "$APP_DST/Contents/Frameworks" ]]; then
  find "$APP_DST/Contents/Frameworks" -maxdepth 2 \( -name "*.framework" -o -name "*.dylib" \) -print0 | \
    while IFS= read -r -d '' item; do
      codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_IDENTITY" "$item"
    done
fi

FINDER_EXT="$APP_DST/Contents/PlugIns/WinPathFinderExtension.appex"
if [[ -d "$FINDER_EXT" ]]; then
  codesign \
    --force \
    --options runtime \
    --timestamp \
    --entitlements "$ROOT_DIR/Extensions/FinderExtension/FinderExtension.entitlements" \
    --sign "$DEVELOPER_ID_IDENTITY" \
    "$FINDER_EXT"
fi

codesign \
  --force \
  --options runtime \
  --timestamp \
  --entitlements "$ROOT_DIR/Sources/Resources/MacExplorer-Direct.entitlements" \
  --sign "$DEVELOPER_ID_IDENTITY" \
  "$APP_DST"

echo "==> Verifying code signature"
codesign --verify --deep --strict --verbose=2 "$APP_DST"

echo "==> Creating DMG at $DMG_PATH"
ln -s /Applications "$DMG_STAGE/Applications"
# Prefer `diskutil image create`: `hdiutil create -srcfolder` is deprecated on newer
# macOS and can fail with "Resource busy" when it cannot unmount its temporary volume.
if diskutil image create from --help >/dev/null 2>&1; then
  diskutil image create from --format UDZO --volumeName "WinPath" "$DMG_STAGE" "$DMG_PATH"
else
  hdiutil create \
    -volname "WinPath" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    "$DMG_PATH"
fi

codesign --force --timestamp --sign "$DEVELOPER_ID_IDENTITY" "$DMG_PATH"

echo "==> Submitting DMG to Apple Notary Service (profile: $NOTARY_PROFILE)"
xcrun notarytool submit "$DMG_PATH" \
  --keychain-profile "$NOTARY_PROFILE" \
  --wait

echo "==> Stapling notarization ticket"
xcrun stapler staple "$DMG_PATH"

echo "==> Verifying Gatekeeper assessment"
spctl -a -t open --context context:primary-signature -v "$DMG_PATH"

SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
render_cask "$VERSION" "$SHA256" "$CASK_OUT"

echo ""
echo "==> Release artifact ready:"
echo "    DMG:    $DMG_PATH"
echo "    SHA256: $SHA256"
echo "    Cask:   $CASK_OUT"

if [[ -n "$TAP_DIR" ]]; then
  mkdir -p "$TAP_DIR/Casks"
  cp "$CASK_OUT" "$TAP_DIR/Casks/winpath.rb"
  echo "    Copied Cask to $TAP_DIR/Casks/winpath.rb"
fi

if [[ "$PUBLISH" == true ]]; then
  echo "==> Publishing GitHub Release v${VERSION}"
  gh release create "v${VERSION}" "$DMG_PATH" \
    --title "WinPath v${VERSION}" \
    --generate-notes
fi

echo "==> Done!"
