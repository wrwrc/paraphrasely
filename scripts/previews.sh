#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/toolchain.sh
source "$ROOT/scripts/toolchain.sh"
OUT="$ROOT/build/previews"

mkdir -p "$OUT"
cd "$ROOT"
swift run paraphrasely-previews "$OUT"

echo
echo "Wrote:"
ls -1 "$OUT"/*.png
