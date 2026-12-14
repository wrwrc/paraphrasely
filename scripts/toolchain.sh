# shellcheck shell=bash
# Meant to be sourced by the other scripts, not executed.
# Picks the toolchain they build with and exports DEVELOPER_DIR for it. The Command Line
# Tools lack the SwiftUI macro plugin, so Paraphrasely needs Xcode. A DEVELOPER_DIR the
# caller already set, or an active Xcode, is left alone. Prints nothing unless it fails.

XCODE_DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"

if [[ -n "${DEVELOPER_DIR:-}" ]]; then
  :
elif [[ "$(xcode-select -p 2>/dev/null || true)" == *.app/Contents/Developer ]]; then
  :
elif [[ -d "$XCODE_DEVELOPER_DIR" ]]; then
  export DEVELOPER_DIR="$XCODE_DEVELOPER_DIR"
else
  {
    echo "error: building Paraphrasely needs Xcode: the Command Line Tools lack the SwiftUI macro plugin."
    echo "Install Xcode in /Applications, or set DEVELOPER_DIR to the Contents/Developer folder of an Xcode elsewhere, for example:"
    echo "  DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer scripts/test.sh"
  } >&2
  exit 1
fi
