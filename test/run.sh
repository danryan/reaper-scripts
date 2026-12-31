#!/usr/bin/env bash
# Runs test_sends.lua in Reaper on Linux.
# Usage: test/run.sh /path/to/portable/REAPER
# WARNING: use a throwaway portable install. This replaces its __startup.lua
# and changes the default track volume.
set -euo pipefail
reaper_dir=$(cd "${1:?usage: run.sh /path/to/portable/REAPER}" && pwd)
repo=$(cd "$(dirname "$0")/.." && pwd)
[ -f "$reaper_dir/reaper.ini" ] || { echo "Not a portable install: $reaper_dir" >&2; exit 1; }
work=$(mktemp -d)
pids=()
trap 'kill "${pids[@]}" 2>/dev/null || true; rm -rf "$work"' EXIT
mkdir -p "$reaper_dir/Scripts" "$reaper_dir/Effects"
cp "$repo"/test/*.jsfx "$reaper_dir/Effects/"
printf 'WORK, REPO = "%s", "%s"\ndofile(REPO .. "/test/test_sends.lua")\n' "$work" "$repo" > "$reaper_dir/Scripts/__startup.lua"
sed -i -E "/^(lastproject|projecttab)/d" "$reaper_dir/reaper.ini"
# New tracks start at -6 dB, a setting that must not reach the Sends folder
sed -i -E '/^deftrackvol=/d; s/^\[reaper\]$/[reaper]\ndeftrackvol=0.5/I' "$reaper_dir/reaper.ini"
export DISPLAY=${TEST_DISPLAY:-:7}
Xvfb "$DISPLAY" -screen 0 1400x900x24 >/dev/null 2>&1 & pids+=($!)
sleep 1
(cd "$reaper_dir" && exec ./reaper -newinst -nosplash -new) >/dev/null 2>&1 & pids+=($!)
for _ in $(seq 120); do
  grep -q "^DONE" "$work/results" 2>/dev/null && break
  sleep .5
done
cat "$work/results" 2>/dev/null || echo "No results. Take a screenshot of $DISPLAY."
grep -q "^DONE 0 failed" "$work/results"
