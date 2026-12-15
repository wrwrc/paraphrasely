#!/usr/bin/env bash
# Refreshes the pictures the README shows, in docs/images/. It re-renders the off-screen
# previews, the animated demo GIFs (scripts/demo.sh) and the icon previews, copies the ones the
# README uses under their README names, and shrinks any file over 150 KB with sips (previews are
# rendered at 2x, so the first step down keeps them sharp on a 1x display). The GIFs are written
# in place and left as rendered. No third-party tool.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/toolchain.sh
source "$ROOT/scripts/toolchain.sh"
DEST="$ROOT/docs/images"
MAX_BYTES=150000

"$ROOT/scripts/previews.sh"
"$ROOT/scripts/demo.sh"
"$ROOT/scripts/icon-previews.sh"

mkdir -p "$DEST"

# destination name, source relative to build/
IMAGES=(
    "app-icon.png icon-previews/Default-256.png"
    "panel-diff-light.png previews/panel-diff-en-light.png"
    "panel-diff-dark.png previews/panel-diff-en-dark.png"
    "modes-editor-light.png previews/modes-editor-custom-light.png"
    "modes-editor-dark.png previews/modes-editor-custom-dark.png"
)

echo
echo "Wrote:"
for entry in "${IMAGES[@]}"; do
    name="${entry%% *}"
    src="$ROOT/build/${entry#* }"
    out="$DEST/$name"
    cp "$src" "$out"
    size="$(stat -f %z "$out")"
    if ((size > MAX_BYTES)); then
        width="$(sips -g pixelWidth "$out" | awk '/pixelWidth/ {print $2}')"
        sips -Z "$((width * 3 / 4))" "$out" >/dev/null
        size="$(stat -f %z "$out")"
    fi
    printf '%8d  %s\n' "$size" "$out"
done
