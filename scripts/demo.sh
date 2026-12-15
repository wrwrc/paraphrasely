#!/usr/bin/env bash
# Renders the README's animated demo, docs/images/demo-light.gif and demo-dark.gif: a document
# with a sentence selected, the panel streaming the rewrite and showing what changed, and the
# rewrite put in place. Every frame is the app's own PanelView drawn off-screen by
# paraphrasely-previews --demo, so nothing is recorded and no window is shown. To also write
# each frame as a PNG for review, run the tool by hand with --frames <dir>. No third-party tool.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/toolchain.sh
source "$ROOT/scripts/toolchain.sh"
OUT="$ROOT/docs/images"

mkdir -p "$OUT"
cd "$ROOT"
swift run paraphrasely-previews --demo "$OUT"

echo
echo "Wrote:"
for gif in "$OUT"/demo-light.gif "$OUT"/demo-dark.gif; do
    width="$(sips -g pixelWidth "$gif" | awk '/pixelWidth/ {print $2}')"
    height="$(sips -g pixelHeight "$gif" | awk '/pixelHeight/ {print $2}')"
    printf '%8d bytes  %s x %s px  %s\n' "$(stat -f %z "$gif")" "$width" "$height" "$gif"
done
