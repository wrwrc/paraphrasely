#!/usr/bin/env bash
set -euo pipefail

# Runs a plain swift command (build, test, ...) under the toolchain the other scripts use.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/toolchain.sh
source "$ROOT/scripts/toolchain.sh"

exec swift "$@"
