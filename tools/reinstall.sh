#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.."
sleep 1
output=$(/bin/bash tools/install.sh 2>&1)
status=$?
printf '%s\n' "$output"
installed=$(printf '%s\n' "$output" | sed -n 's/^Installed: //p' | tail -1)
if [[ -n $installed && -d $installed ]]; then open "$installed"; else open -b local.codex.ClipEdge; fi
echo "Reinstall finished (exit $status)."
exit "$status"
