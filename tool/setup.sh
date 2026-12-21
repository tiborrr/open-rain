#!/usr/bin/env bash
# Makes a fresh checkout or worktree ready to build and test. Safe to repeat.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tool/flutter pub get --enforce-lockfile

# Flutter generates android/gradlew (it is not checked in), so a fresh
# checkout has none until something builds for Android.
if [ -n "${ANDROID_HOME:-}" ] || [ -d "$HOME/Library/Android/sdk" ] || [ -d "$HOME/Android/Sdk" ]; then
  [ -x android/gradlew ] || tool/flutter build apk --config-only >/dev/null
fi
echo "Ready. Next: tool/check.sh, tool/smoke.sh ios, tool/smoke.sh android"
