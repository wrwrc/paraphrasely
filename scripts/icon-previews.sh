#!/usr/bin/env bash
# Renders Resources/AppIcon.icon with Icon Composer's ictool into build/icon-previews/, in the
# six appearances ictool accepts and six sizes: <Rendition>-<size>.png, e.g. Default-1024.png.
# Overrides: ICTOOL (the ictool binary), TINT_COLOR and TINT_STRENGTH (0..1, for the Tinted ones).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/toolchain.sh
source "$ROOT/scripts/toolchain.sh"

SRC="$ROOT/Resources/AppIcon.icon"
OUT="$ROOT/build/icon-previews"
GENERATION=27
TINT_COLOR="${TINT_COLOR:-0.60}"
TINT_STRENGTH="${TINT_STRENGTH:-0.75}"
RENDITIONS=(Default Dark TintedLight TintedDark ClearLight ClearDark)
SIZES=(1024 256 128 64 32 16)

# Icon Composer sits next to the developer directory, inside Xcode.app/Contents/Applications.
DEV_DIR="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
ICTOOL="${ICTOOL:-$DEV_DIR/../Applications/Icon Composer.app/Contents/Executables/ictool}"

die() {
  echo "error: $*" >&2
  exit 1
}

[[ -d "$SRC" ]] || die "the icon source is missing: $SRC"
[[ -f "$SRC/icon.json" ]] || die "no icon.json inside: $SRC"
[[ -x "$ICTOOL" ]] || die "ictool not found or not executable: $ICTOOL (it ships with Icon Composer, inside Xcode)"

mkdir -p "$OUT"

written=()
for r in "${RENDITIONS[@]}"; do
  tint=()
  case "$r" in Tinted*) tint=(--tint-color "$TINT_COLOR" --tint-strength "$TINT_STRENGTH") ;; esac
  for s in "${SIZES[@]}"; do
    f="$OUT/$r-$s.png"
    rm -f "$f"
    # ictool prints "{ }" on success, but it can fail with exit 255 and no file.
    if ! msg=$("$ICTOOL" "$SRC" --export-image --output-file "$f" --platform macOS \
      --rendition "$r" --width "$s" --height "$s" --scale 1 \
      --design-generation "$GENERATION" ${tint[@]+"${tint[@]}"} 2>&1); then
      die "ictool failed for $r at $s px: $msg"
    fi
    [[ -s "$f" ]] || die "ictool exited 0 but wrote no file for $r at $s px: $f ($msg)"
    written+=("$f")
  done
done

echo
echo "Wrote:"
printf '%s\n' "${written[@]}"
