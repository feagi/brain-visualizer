#!/usr/bin/env bash
# Runs Brain Visualizer's GDScript tests, each in its own headless Godot: every test_*.gd that extends
# SceneTree, and every test_*.gd that quits by itself and has a scene of the same name.
#
# A test fails when it exits with an error, takes too long, or Godot reports a script error while it runs.
# GDScript has no exceptions: a test function that hits a script error just stops and returns nothing, which
# counts as 0 failures. A test whose script doesn't even load would print PASS.
#
# Usage: scripts/run_godot_tests.sh [--project DIR] [FILTER...]
#   --project DIR  Godot project to test (default: godot_source). It must have been imported once. Godot may
#                  rewrite files of a project it opens, so point this at a copy to keep a checkout clean.
#   FILTER         only run tests whose path contains one of these
# Env:   GODOT_BIN     Godot 4.7 binary (default: /Applications/Godot 4.7.app/...)
#        TEST_TIMEOUT  seconds a test may take (default: 120)
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$HERE/../godot_source"
FILTERS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --project) PROJECT="${2:?--project needs a folder}"; shift ;;
    -h|--help) sed -n '2,/^set /p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
    -*) echo "ERROR: unknown option $1" >&2; exit 2 ;;
    *) FILTERS+=("$1") ;;
  esac
  shift
done
GODOT_BIN="${GODOT_BIN:-/Applications/Godot 4.7.app/Contents/MacOS/Godot}"
TEST_TIMEOUT="${TEST_TIMEOUT:-120}"
[[ -x "$GODOT_BIN" ]] || { echo "ERROR: Godot binary not found: $GODOT_BIN (set GODOT_BIN)" >&2; exit 2; }
cd "$PROJECT" || exit 2
[[ -f .godot/global_script_class_cache.cfg ]] || { echo "ERROR: $PWD was never imported. Run: Godot --headless --path \"$PWD\" --import" >&2; exit 2; }

wanted() {
  [[ ${#FILTERS[@]} -eq 0 ]] && return 0
  local filter
  for filter in "${FILTERS[@]}"; do [[ "$1" == *"$filter"* ]] && return 0; done
  return 1
}

LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT
# The list is complete before the first test starts, so no test can take from it
tests=()
while IFS= read -r test; do
  test="${test#./}"
  wanted "$test" || continue
  if grep -qE '^extends SceneTree' "$test" || { [[ -f "${test%.gd}.tscn" ]] && grep -q 'get_tree().quit(' "$test"; }; then
    tests+=("$test")
  fi
done < <(find . -name 'test_*.gd' -not -path './.godot/*' | sort)
[[ ${#tests[@]} -gt 0 ]] || { echo "ERROR: no test matched" >&2; exit 2; }

passed=0
failed=()
for test in "${tests[@]}"; do
  if grep -qE '^extends SceneTree' "$test"; then
    run=(--script res://tests/run_test.gd)
  else
    run=("res://${test%.gd}.tscn")
  fi
  # Without its address, BV doesn't look for the desktop app
  BV_TEST="res://$test" FEAGI_DESKTOP_EVENTS_WS_URL="" perl -e 'alarm shift; exec @ARGV' "$TEST_TIMEOUT" "$GODOT_BIN" --headless --path . "${run[@]}" > "$LOG" 2>&1 < /dev/null
  code=$?
  reason=""
  if [[ $code -eq 142 ]]; then
    reason="took over $TEST_TIMEOUT s"
  elif grep -qE '^SCRIPT ERROR|^ERROR: Failed to load script' "$LOG"; then
    reason="script error"
  elif [[ $code -ne 0 ]]; then
    reason="exit code $code"
  fi
  if [[ -z "$reason" ]]; then
    passed=$((passed + 1))
    echo "PASS  $test"
  else
    failed+=("$test")
    echo "FAIL  $test ($reason)"
    grep -E '^(SCRIPT ERROR|ERROR|FAIL)' "$LOG" | awk '!seen[$0]++' | head -8 | sed 's/^/        /'
  fi
done

echo "$passed passed, ${#failed[@]} failed, of ${#tests[@]}"
[[ ${#failed[@]} -eq 0 ]]
