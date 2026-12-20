#!/bin/bash
set -euo pipefail

# MyClipboard — automated build & packaging
# Compiles pure Swift (SwiftUI+AppKit+Carbon) with ZERO external deps
# Targets Apple Silicon arm64 macOS 13.0, creates /Applications/MyClipboard.app, ad-hoc signs.

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="MyClipboard"
BUNDLE_ID="com.doudou.MyClipboard"  # CFBundleIdentifier / LSUIElement defined in Info.plist (LSUIElement=true)
BUILD_DIR="$SCRIPT_DIR/.build"
APP_BUNDLE="/Applications/${APP_NAME}.app"

# Allow override for testing / Linux CI: APP_BUNDLE_OUT
if [[ -n "${APP_BUNDLE_OUT:-}" ]]; then
  APP_BUNDLE="$APP_BUNDLE_OUT"
fi

echo "==> MyClipboard build"
echo "    SCRIPT_DIR: $SCRIPT_DIR"
echo "    APP_BUNDLE: $APP_BUNDLE"

# ---------------------------------------------------------------------------
# Preflight: check for swiftc (Xcode Command Line Tools)
# ---------------------------------------------------------------------------
if ! command -v swiftc &>/dev/null; then
  echo ""
  echo "ERROR: swiftc not found."
  echo "This project requires Xcode Command Line Tools on macOS."
  echo "  • Install Xcode from the App Store, then run:  xcode-select --install"
  echo "  • Or install Command Line Tools only:  xcode-select --install"
  echo ""
  echo "On non-macOS hosts (Linux CI), compilation is skipped — sources are validated only."
  echo "To validate Swift syntax on Linux, install Swift toolchain from https://swift.org/install/"
  echo ""
  # Try to validate Swift syntax if possible (optional)
  if command -v python3 &>/dev/null; then
    echo "==> Running lightweight Swift source validation (heuristic)..."
    python3 -c "
import pathlib, re, sys
src = pathlib.Path('$SCRIPT_DIR/Sources')
errs=[]
for f in src.glob('*.swift'):
    t=f.read_text()
    if 'import ' not in t:
        errs.append(f'{f.name}: missing import')
    # check braces balance (rough)
    if t.count('{') != t.count('}'):
        errs.append(f'{f.name}: mismatched braces')
    if t.count('(') != t.count(')'):
        errs.append(f'{f.name}: mismatched parens')
for e in errs:
    print('  WARN: '+e)
if not errs:
    print('  OK — all sources pass heuristic checks')
"
  fi
  echo ""
  echo "Bundle creation skipped on this host. On a Mac, re-run:  ./build.sh"
  exit 0
fi

echo "==> swiftc: $(swiftc --version | head -n1)"
echo "==> xcrun: $(xcrun --show-sdk-path 2>/dev/null || echo 'no xcrun')"

# ---------------------------------------------------------------------------
# Collect sources
# ---------------------------------------------------------------------------
SOURCES=( "$SCRIPT_DIR/Sources"/*.swift )
if [[ ${#SOURCES[@]} -eq 0 ]]; then
  echo "ERROR: No Swift sources found in $SCRIPT_DIR/Sources"
  exit 1
fi
echo "==> Sources:"
for s in "${SOURCES[@]}"; do echo "      - $(basename "$s")"; done

# ---------------------------------------------------------------------------
# Prepare bundle structure
# ---------------------------------------------------------------------------
echo "==> Preparing bundle at $APP_BUNDLE"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"
mkdir -p "$BUILD_DIR"

# ---------------------------------------------------------------------------
# Compile
# ---------------------------------------------------------------------------
SDK_PATH="$(xcrun --show-sdk-path 2>/dev/null || echo "")"
SDK_FLAGS=()
if [[ -n "$SDK_PATH" ]]; then
  SDK_FLAGS=(-sdk "$SDK_PATH")
fi

echo "==> Compiling (arm64-apple-macos13.0)..."
set -x
swiftc \
  "${SDK_FLAGS[@]}" \
  -target arm64-apple-macos13.0 \
  -o "$BUILD_DIR/$APP_NAME" \
  -framework AppKit \
  -framework SwiftUI \
  -framework Carbon \
  -framework ServiceManagement \
  -framework ApplicationServices \
  -framework Combine \
  -parse-as-library \
  -O \
  -warn-concurrency \
  "${SOURCES[@]}"
set +x

# ---------------------------------------------------------------------------
# Assemble bundle
# ---------------------------------------------------------------------------
echo "==> Assembling bundle..."
cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$SCRIPT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

# Optional PkgInfo
echo -n "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

# ---------------------------------------------------------------------------
# Ad-hoc code sign (so Accessibility permission survives rebuilds)
# ---------------------------------------------------------------------------
echo "==> Ad-hoc signing..."
if command -v codesign &>/dev/null; then
  codesign --force --deep --sign - "$APP_BUNDLE" 2>&1 || {
    echo "WARN: codesign failed (non-fatal on some configs)"
  }
  echo "    codesign verify: $(codesign --verify --verbose "$APP_BUNDLE" 2>&1 | head -n5 || true)"
else
  echo "WARN: codesign not found — skipping signing"
fi

# ---------------------------------------------------------------------------
# Verify
# ---------------------------------------------------------------------------
echo ""
echo "==> Verifying bundle..."
ls -lh "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
echo "--- Info.plist ---"
plutil -p "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || cat "$APP_BUNDLE/Contents/Info.plist"
echo ""
if codesign -dv "$APP_BUNDLE" 2>&1 | head -n10; then true; fi

echo ""
echo "==> Build succeeded: $APP_BUNDLE"
echo "    Launch with:  open \"$APP_BUNDLE\""
echo "    (First launch: grant Accessibility in System Settings > Privacy & Security > Accessibility)"
