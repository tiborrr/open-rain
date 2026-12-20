#!/usr/bin/env bash
# Makes a fresh checkout or worktree ready to build and test. Safe to repeat.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tool/flutter pub get --enforce-lockfile
echo "Ready. Next: tool/check.sh, tool/smoke.sh ios, tool/smoke.sh android"
