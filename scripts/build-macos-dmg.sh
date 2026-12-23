#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

SKIP_NOTARIZE=false
VERSION=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-notarize)
      SKIP_NOTARIZE=true
      shift
      ;;
    --version)
      VERSION="${2:-}"
      shift 2
      ;;
    -h|--help)
      echo "Usage: $0 [--version X.Y.Z] [--skip-notarize]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "$VERSION" ]]; then
  VERSION="$(awk -F'"' '/MARKETING_VERSION:/ {print $2; exit}' project.yml)"
fi

if [[ -z "$VERSION" ]]; then
  echo "Could not determine MARKETING_VERSION from project.yml" >&2
  exit 1
fi

BUILD_NUMBER="$(awk -F'"' '/CURRENT_PROJECT_VERSION:/ {print $2; exit}' project.yml)"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SPARKLE_BUILD_VERSION="$(python3 - "$VERSION" "$BUILD_NUMBER" <<'PY'
import sys
parts = [int(p) for p in sys.argv[1].split(".")]
while len(parts) < 3:
    parts.append(0)
build = int(sys.argv[2])
print(parts[0] * 1_000_000 + parts[1] * 10_000 + parts[2] * 100 + build)
PY
)"

TEAM_ID="${EPHYRIO_TEAM_ID:-Q2U989KS97}"
SIGNING_IDENTITY="${EPHYRIO_DEVELOPER_ID:-Developer ID Application: Lucas Calefi Giglio (Q2U989KS97)}"

OUT_DIR="$ROOT/build/macos-direct"
ARCHIVE_PATH="$OUT_DIR/Ephyrio-$VERSION-macOS.xcarchive"
STAGE_DIR="$OUT_DIR/dmg-stage"
DMG_PATH="$OUT_DIR/Ephyrio-$VERSION-macOS.dmg"
SHA_PATH="$DMG_PATH.sha256"
APPCAST_PATH="$OUT_DIR/appcast.xml"

# Load App Store Connect API credentials from .env.local without printing secrets.
if [[ "$SKIP_NOTARIZE" == false && -f "$ROOT/.env.local" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    trimmed="${line#"${line%%[![:space:]]*}"}"
    [[ -z "$trimmed" || "$trimmed" == \#* ]] && continue
    key="${trimmed%%=*}"
    value="${trimmed#*=}"
    key="${key%"${key##*[![:space:]]}"}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    if [[ "$value" == \"*\" && "$value" == *\" ]]; then
      value="${value:1:${#value}-2}"
    elif [[ "$value" == \'*\' && "$value" == *\' ]]; then
      value="${value:1:${#value}-2}"
    fi
    case "$key" in
      ASC_KEY_ID|ASC_ISSUER_ID|ASC_KEY_FILEPATH)
        if [[ -z "${!key:-}" ]]; then
          export "$key=$value"
        fi
        ;;
    esac
  done < "$ROOT/.env.local"
fi

if [[ "$SKIP_NOTARIZE" == false ]]; then
  if [[ -z "${ASC_KEY_ID:-}" || -z "${ASC_ISSUER_ID:-}" || -z "${ASC_KEY_FILEPATH:-}" ]]; then
    echo "Missing ASC_KEY_ID, ASC_ISSUER_ID, or ASC_KEY_FILEPATH. Copy .env.local.example to .env.local or pass --skip-notarize." >&2
    exit 1
  fi
  if [[ ! -f "$ASC_KEY_FILEPATH" ]]; then
    echo "App Store Connect API key file not found at ASC_KEY_FILEPATH." >&2
    exit 1
  fi
fi

echo "==> Regenerating Xcode project (version $VERSION)..."
xcodegen generate

rm -rf "$ARCHIVE_PATH" "$STAGE_DIR" "$DMG_PATH" "$SHA_PATH" "$APPCAST_PATH"
mkdir -p "$OUT_DIR" "$STAGE_DIR"

echo "==> Archiving Ephyrio-macOS-Direct (Release, universal arm64 + x86_64, Sparkle build $SPARKLE_BUILD_VERSION)..."
xcodebuild archive \
  -project Ephyrio.xcodeproj \
  -scheme Ephyrio-macOS-Direct \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -archivePath "$ARCHIVE_PATH" \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION" \
  CURRENT_PROJECT_VERSION="$SPARKLE_BUILD_VERSION" \
  ENABLE_HARDENED_RUNTIME=YES \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$SIGNING_IDENTITY" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  OTHER_CODE_SIGN_FLAGS="--timestamp"

APP_PATH="$ARCHIVE_PATH/Products/Applications/Ephyrio.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "Archived app not found at $APP_PATH" >&2
  exit 1
fi

SPARKLE_FRAMEWORK="$APP_PATH/Contents/Frameworks/Sparkle.framework"
if [[ -d "$SPARKLE_FRAMEWORK" ]]; then
  echo "==> Signing nested Sparkle components with Developer ID + Hardened Runtime..."
  for item in \
    "$SPARKLE_FRAMEWORK/Versions/B/XPCServices/Installer.xpc" \
    "$SPARKLE_FRAMEWORK/Versions/B/XPCServices/Downloader.xpc" \
    "$SPARKLE_FRAMEWORK/Versions/B/Autoupdate" \
    "$SPARKLE_FRAMEWORK/Versions/B/Updater.app" \
    "$SPARKLE_FRAMEWORK"; do
    if [[ -e "$item" ]]; then
      codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$item"
    fi
  done
  codesign --force --options runtime --timestamp --entitlements "$ROOT/macOS/App/Ephyrio-Direct.entitlements" --sign "$SIGNING_IDENTITY" "$APP_PATH"
fi

echo "==> Verifying architecture and signature..."
ARCH_INFO="$(lipo -info "$APP_PATH/Contents/MacOS/Ephyrio")"
echo "    $ARCH_INFO"
if [[ "$ARCH_INFO" != *"arm64"* || "$ARCH_INFO" != *"x86_64"* ]]; then
  echo "Expected universal binary containing arm64 and x86_64" >&2
  exit 1
fi

codesign --verify --deep --strict --verbose=2 "$APP_PATH"
SIGN_DETAILS="$(codesign -dvv "$APP_PATH" 2>&1)"
if [[ "$SIGN_DETAILS" != *"Developer ID Application"* ]]; then
  echo "Expected Developer ID Application signature on app bundle" >&2
  exit 1
fi
if [[ "$SIGN_DETAILS" != *"flags="* || "$SIGN_DETAILS" != *"runtime"* ]]; then
  echo "Expected Hardened Runtime flag on app bundle" >&2
  exit 1
fi

echo "==> Staging and building DMG..."
ditto "$APP_PATH" "$STAGE_DIR/Ephyrio.app"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
  -volname "Ephyrio" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$STAGE_DIR"

echo "==> Signing DMG..."
codesign --force --sign "$SIGNING_IDENTITY" --timestamp "$DMG_PATH"

if [[ "$SKIP_NOTARIZE" == false ]]; then
  echo "==> Submitting DMG for Apple Notarization..."
  xcrun notarytool submit "$DMG_PATH" \
    --key "$ASC_KEY_FILEPATH" \
    --key-id "$ASC_KEY_ID" \
    --issuer "$ASC_ISSUER_ID" \
    --wait

  echo "==> Stapling notarization ticket..."
  xcrun stapler staple "$DMG_PATH"
  xcrun stapler validate "$DMG_PATH"

  echo "==> Verifying Gatekeeper assessment on DMG..."
  spctl --assess --type open --context context:primary-signature -v "$DMG_PATH"

  MOUNT_DIR="$(mktemp -d)"
  cleanup_mount() {
    if mount | grep -q " on $MOUNT_DIR "; then
      hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
    fi
    rm -rf "$MOUNT_DIR"
  }
  trap cleanup_mount EXIT

  hdiutil attach "$DMG_PATH" -nobrowse -readonly -mountpoint "$MOUNT_DIR" -quiet
  echo "==> Verifying Gatekeeper assessment on mounted Ephyrio.app..."
  spctl --assess --type execute --verbose "$MOUNT_DIR/Ephyrio.app"
  hdiutil detach "$MOUNT_DIR" -quiet
  trap - EXIT
  rm -rf "$MOUNT_DIR"
else
  echo "==> Skipping notarization (--skip-notarize)."
fi

echo "==> Writing SHA-256 checksum..."
(cd "$OUT_DIR" && shasum -a 256 "$(basename "$DMG_PATH")") > "$SHA_PATH"

SIGN_UPDATE="$(find "$HOME/Library/Developer/Xcode/DerivedData" -path "*/Ephyrio-*/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update" -type f 2>/dev/null | head -n1 || true)"
if [[ -n "$SIGN_UPDATE" && -x "$SIGN_UPDATE" ]]; then
  echo "==> Signing DMG with Sparkle EdDSA key and generating appcast.xml..."
  ED_SIGNATURE="$("$SIGN_UPDATE" -p "$DMG_PATH")"
  python3 "$ROOT/scripts/generate-appcast.py" \
    --version "$VERSION" \
    --build "$SPARKLE_BUILD_VERSION" \
    --dmg "$DMG_PATH" \
    --signature "$ED_SIGNATURE" \
    --output "$APPCAST_PATH"
else
  echo "Warning: Sparkle sign_update binary not found in DerivedData; skipping appcast.xml." >&2
fi

echo "==> Done!"
ls -lh "$DMG_PATH" "$SHA_PATH" "$APPCAST_PATH" 2>/dev/null || ls -lh "$DMG_PATH" "$SHA_PATH"
cat "$SHA_PATH"
