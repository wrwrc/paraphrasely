#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLT="/Library/Developer/CommandLineTools"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Plain `swift test` cannot see the Testing framework under the Command Line Tools
# and then runs zero tests, so pass the framework flags in that case only.
DEV="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
FLAGS=()
if [[ "${DEV%/}" == "$CLT" ]]; then
  F="$CLT/Library/Developer/Frameworks"
  FLAGS=(-Xswiftc -F -Xswiftc "$F" -Xlinker -rpath -Xlinker "$F"
    -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays)
fi

# parse_summary FILE: prints "STATUS COUNT SKIPPED" from Swift Testing's summary line,
# where STATUS is passed, failed or none (no summary line found).
parse_summary() {
  local line
  line="$(grep -E '^(✔|✘) Test run with [0-9]+ tests? ' "$1" | tail -n 1 || true)"
  if [[ -z "$line" ]]; then
    echo "none 0 0"
    return
  fi
  local status=failed count skipped=0
  [[ "$line" == ✔* ]] && status=passed
  [[ "$line" == *" failed "* ]] && status=failed
  count="$(sed -E 's/.*Test run with ([0-9]+) tests?.*/\1/' <<<"$line")"
  if [[ "$line" =~ ([0-9]+)\ (tests?\ )?skipped ]]; then
    skipped="${BASH_REMATCH[1]}"
  fi
  echo "$status $count $skipped"
}

NAMES=()
RESULTS=()
FAILURES=()
TOTAL=0

run_package() {
  local name="$1" dir="$2" log status count skipped rc=0
  log="$WORK/${name//\//_}.log"
  echo
  echo "==> Testing $name"
  swift test --package-path "$dir" ${FLAGS[@]+"${FLAGS[@]}"} 2>&1 | tee "$log" && rc=0 || rc=${PIPESTATUS[0]}
  read -r status count skipped < <(parse_summary "$log")
  NAMES+=("$name")
  local cell="$count tests"
  [[ "$skipped" != 0 ]] && cell="$cell, $skipped skipped"
  if ((rc != 0)); then
    RESULTS+=("FAILED ($cell)")
    FAILURES+=("$name: swift test exited with status $rc")
  elif [[ "$status" == none ]]; then
    RESULTS+=("FAILED (no summary)")
    FAILURES+=("$name: no Swift Testing summary line found (zero tests run?)")
  elif [[ "$status" == failed ]]; then
    RESULTS+=("FAILED ($cell)")
    FAILURES+=("$name: Swift Testing reported failures")
  elif ((count == 0)); then
    RESULTS+=("FAILED (0 tests)")
    FAILURES+=("$name: the test run contained 0 tests")
  else
    RESULTS+=("$cell")
    TOTAL=$((TOTAL + count))
  fi
}

run_package "root" "$ROOT"
run_package "Packages/ParaphraseKit" "$ROOT/Packages/ParaphraseKit"
run_package "Packages/SelectionKit" "$ROOT/Packages/SelectionKit"
run_package "Packages/PropertyKit" "$ROOT/Packages/PropertyKit"

echo
echo "Package                  Result"
echo "-----------------------  ----------------------"
for i in "${!NAMES[@]}"; do
  printf '%-23s  %s\n' "${NAMES[$i]}" "${RESULTS[$i]}"
done
echo

if ((${#FAILURES[@]} > 0)); then
  for f in "${FAILURES[@]}"; do
    echo "FAILED: $f" >&2
  done
  exit 1
fi

echo "All $TOTAL tests passed in ${#NAMES[@]} packages."
