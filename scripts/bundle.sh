#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/toolchain.sh
source "$ROOT/scripts/toolchain.sh"
cd "$ROOT"

NAME="Paraphrasely"
APP="$ROOT/build/$NAME.app"

echo "==> Building $NAME (release)"
swift build -c release --product "$NAME"
BIN_DIR="$(swift build -c release --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$NAME" "$APP/Contents/MacOS/$NAME"

# SwiftPM resource bundles, if any.
shopt -s nullglob
for b in "$BIN_DIR"/*.bundle; do
  cp -R "$b" "$APP/Contents/Resources/"
done
shopt -u nullglob

printf 'APPL????' >"$APP/Contents/PkgInfo"

cat >"$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key>
	<string>app.paraphrasely.Paraphrasely</string>
	<key>CFBundleName</key>
	<string>Paraphrasely</string>
	<key>CFBundleDisplayName</key>
	<string>Paraphrasely</string>
	<key>CFBundleExecutable</key>
	<string>Paraphrasely</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHighResolutionCapable</key>
	<true/>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"

# Signing identity: CODESIGN_IDENTITY, else the first valid identity, else ad hoc.
IDENTITY="${CODESIGN_IDENTITY:-}"
if [[ -n "$IDENTITY" ]]; then
  echo "==> Signing with the identity from CODESIGN_IDENTITY"
else
  # Lines look like:  1) <40 hex SHA-1> "Kind: Person (TEAMID)"
  LINE="$(security find-identity -v -p codesigning | grep -E '^ *[0-9]+\) [0-9A-Fa-f]{40} ' | head -n 1 || true)"
  if [[ -n "$LINE" ]]; then
    IDENTITY="$(awk '{print $2}' <<<"$LINE")"
    KIND="$(sed -E 's/^[^"]*"([^":]*):.*$/\1/' <<<"$LINE")"
    echo "==> Signing with the first valid identity: $IDENTITY ($KIND)"
  fi
fi

if [[ -n "$IDENTITY" ]]; then
  codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$APP"
else
  echo "WARNING: no signing identity found; signing ad hoc." >&2
  echo "WARNING: macOS ties the Accessibility grant to the signature, so with ad hoc signing it forgets the grant on every rebuild." >&2
  echo "WARNING: After each rebuild, remove $NAME from System Settings > Privacy & Security > Accessibility and add it again, or set CODESIGN_IDENTITY / install a development certificate." >&2
  codesign --force --options runtime --timestamp=none --sign - "$APP"
fi

codesign --verify --deep --strict "$APP"
echo "==> Bundle ready: $APP"
