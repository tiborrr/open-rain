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

# The test dataset replaces the live weather services. This also compiles the
# app once, so the first test after this is fast. A branch with a broken test
# still gets its worktree.
if log=$(tool/flutter test test/canned_weather_test.dart 2>&1); then
  echo "Test dataset works: tests and tool/smoke.sh need no live weather services."
else
  tail -40 <<<"$log" >&2
  echo "WARNING: the test dataset fails here (test/canned_weather_test.dart, above)." >&2
fi
echo "Ready. Next: tool/check.sh, tool/smoke.sh ios, tool/smoke.sh android"
