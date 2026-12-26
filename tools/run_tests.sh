#!/usr/bin/env bash
# Runs every headless suite in parallel. Each gets its own XDG_DATA_HOME, so
# suites cannot race on user:// files and never touch real saves or settings.
# Usage: tools/run_tests.sh [suite ...]     (GODOT=/path/to/godot to override)
set -u
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
suites=("$@")
if [ ${#suites[@]} -eq 0 ]; then
	for f in scripts/tests/test_*.gd scripts/tests/smoke_test.gd; do
		suites+=("$(basename "$f" .gd)")
	done
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pids=()
for s in "${suites[@]}"; do
	XDG_DATA_HOME="$work/$s" timeout 90 "$GODOT" --headless --path . \
		--script "res://scripts/tests/$s.gd" >"$work/$s.log" 2>&1 &
	pids+=($!)
done
failed=0
for i in "${!suites[@]}"; do
	s="${suites[$i]}"
	rc=0
	wait "${pids[$i]}" || rc=$?
	# A script error aborts a test function without failing it, so look for one.
	if [ "$rc" -ne 0 ] || grep -qE 'SCRIPT ERROR|Parse Error' "$work/$s.log"; then
		echo "FAIL $s (exit $rc)"
		grep -vE 'ObjectDB|resources still in use|^ *at:' "$work/$s.log" | tail -25
		failed=1
	else
		echo "ok   $s: $(grep -E '^OK' "$work/$s.log" | head -1)"
	fi
done
exit $failed
