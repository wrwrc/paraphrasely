#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/toolchain.sh
source "$ROOT/scripts/toolchain.sh"
CONFIG="$ROOT/.swift-format"

usage() {
  echo "usage: scripts/lint.sh [--fix]" >&2
  echo "  (no argument)  lint every Swift file the repository owns; exit 1 on findings" >&2
  echo "  --fix          reformat in place, then lint again" >&2
}

FIX=0
case "${1-}" in
  "") ;;
  --fix) FIX=1 ;;
  *)
    usage
    exit 2
    ;;
esac
if (($# > 1)); then
  usage
  exit 2
fi

# Every package the repository owns: the root plus each Packages/*/ directory.
PACKAGES=("$ROOT")
for p in "$ROOT"/Packages/*/; do
  [[ -d "$p" ]] && PACKAGES+=("${p%/}")
done

# Package.swift, Sources and Tests of each package; .build/ and build/ are skipped.
FILES=()
for pkg in "${PACKAGES[@]}"; do
  [[ -f "$pkg/Package.swift" ]] && FILES+=("$pkg/Package.swift")
  for sub in Sources Tests; do
    [[ -d "$pkg/$sub" ]] || continue
    while IFS= read -r f; do
      FILES+=("$f")
    done < <(find "$pkg/$sub" \( -name .build -o -name build \) -prune -o -type f -name '*.swift' -print | sort)
  done
done

if ((${#FILES[@]} == 0)); then
  echo "lint: no Swift files found" >&2
  exit 1
fi

lint() {
  swift format lint --strict --parallel --configuration "$CONFIG" "${FILES[@]}"
}

if ((FIX)); then
  swift format format --in-place --parallel --configuration "$CONFIG" "${FILES[@]}"
fi

if lint; then
  echo "lint: ${#FILES[@]} Swift files clean"
else
  echo "lint: findings above; run scripts/lint.sh --fix to reformat" >&2
  exit 1
fi
