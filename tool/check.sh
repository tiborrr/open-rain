#!/usr/bin/env bash
# The checks every change must pass. No device needed.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

tool/flutter pub get --enforce-lockfile >/dev/null
tool/flutter analyze --fatal-infos
tool/flutter test
if [ -n "${ANDROID_HOME:-}" ] || [ -d "$HOME/Library/Android/sdk" ] || [ -d "$HOME/Android/Sdk" ]; then
  ./android/gradlew -p android help -q >/dev/null
else
  echo "Skipped the Gradle check: no Android SDK here"
fi
echo "All checks passed"
