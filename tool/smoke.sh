#!/usr/bin/env bash
# Runs the real app on the test dataset on a simulator, emulator or phone
# (integration_test/app_test.dart). Screenshots: build/screenshots/, with those
# of the run before in build/screenshots.previous/. Full log: build/smoke.log.
#
#   tool/smoke.sh ios [simulator name or id]
#   tool/smoke.sh android [emulator name]
#   tool/smoke.sh phone     Android phone over USB or wireless adb, real location
#   SMOKE_WEATHER=snow tool/smoke.sh ios         other weather than rain, by a name
#                                   from CannedWeather (test/support/canned_weather.dart)
#   SMOKE_WEATHER=live tool/smoke.sh ios         the real Open-Meteo and KNMI
#   SMOKE_LOCATION=53.2,6.5 tool/smoke.sh ios    (for example where it rains)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Utrecht by default: not Amsterdam, which is the app's fallback.
IFS=, read -r lat lon <<<"${SMOKE_LOCATION:-52.0907,5.1214}"

# Before the build: a typing error would only show after minutes.
weather="${SMOKE_WEATHER:-rain}"
# Without `offline`: the test needs a dashboard.
names=$(sed -nE '/^enum CannedWeather/,/const CannedWeather/s/^  ([a-zA-Z]+)\(.*/\1/p' \
  test/support/canned_weather.dart | grep -vx offline)
if [ "$weather" != live ] && ! grep -qx -- "$weather" <<<"$names"; then
  echo "Unknown SMOKE_WEATHER: $weather. Use live or one of:" $names >&2
  exit 2
fi

test=integration_test/app_test.dart
log="$PWD/build/smoke.log"
mkdir -p build
: >"$log"

quietly() { # command: to the log, and to the terminal only if it fails
  "$@" >>"$log" 2>&1 || { tail -60 "$log" >&2; echo "Failed. Full log: $log" >&2; exit 1; }
}

build() { # flutter build arguments
  echo "Building, with weather: $weather"
  quietly tool/flutter build "$@" --debug --target="$test" \
    --dart-define=SMOKE_WEATHER="$weather"
  echo "Built. The test no longer reads the source, so you can edit it again."
}

drive() { # device, built app
  rm -rf build/screenshots.previous
  [ ! -d build/screenshots ] || mv build/screenshots build/screenshots.previous
  echo "Testing"
  quietly tool/flutter drive --driver=test_driver/integration_test.dart \
    --target="$test" --use-application-binary="$2" -d "$1"
  # KNMI's trouble does not fail the test, but explains a missing radar.
  grep -oE 'KNMI [^:]*: [0-9]{3} |KNMI radar tiles that failed: [1-9][0-9]*' "$log" | sort | uniq -c || true
  # The app hides a refused request, as it does a failing server.
  if grep 'CannedServer: ' "$log" | sort -u >&2; then
    echo "Failed: the dataset does not know these requests. Full log: $log" >&2
    exit 1
  fi
  echo "Passed. Full log: $log"
  echo "Screenshots:"; ls "$PWD"/build/screenshots/*.png
}

sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
adb="$sdk/platform-tools/adb"

case "${1:-}" in
  ios)
    # A running iPhone, else the newest one installed.
    id=$(xcrun simctl list devices available -j | WANT="${2:-}" python3 -c '
import json, os, sys
want = os.environ["WANT"]
runtimes = json.load(sys.stdin)["devices"]
def version(r): return [int(n) for n in r.rsplit("iOS-", 1)[1].split("-")]
phones = [d for r in sorted((r for r in runtimes if "iOS-" in r), key=version, reverse=True)
          for d in runtimes[r]
          if (want in (d["name"], d["udid"]) if want else d["name"].startswith("iPhone"))]
phones.sort(key=lambda d: d["state"] != "Booted")
print(phones[0]["udid"] if phones else "")')
    [ -n "$id" ] || { echo "No iPhone simulator found. Add one in Xcode." >&2; exit 1; }
    xcrun simctl bootstatus "$id" -b >/dev/null
    xcrun simctl location "$id" set "$lat,$lon"
    build ios --simulator
    app=build/ios/iphonesimulator/Runner.app
    # A permission only sticks once the app is installed.
    xcrun simctl install "$id" "$app"
    xcrun simctl privacy "$id" grant location \
      "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")"
    drive "$id" "$app"
    ;;
  android)
    id=$("$adb" devices | awk '/^emulator-.*device$/ {print $1; exit}')
    if [ -z "$id" ]; then
      avd="${2:-$("$sdk/emulator/emulator" -list-avds | head -1)}"
      [ -n "$avd" ] || { echo "No Android emulator found. Add one in Android Studio." >&2; exit 1; }
      # Our own port, so we never take or stop the emulator of another session.
      port=5556
      while "$adb" devices | grep -q "^emulator-$port" || nc -z localhost "$port" 2>/dev/null; do
        port=$((port + 2))
        [ "$port" -le 5680 ] || { echo "No free port for an emulator." >&2; exit 1; }
      done
      # Read-only: the test leaves nothing behind on the emulator.
      "$sdk/emulator/emulator" -avd "$avd" -port "$port" -read-only -no-snapshot -no-window \
        -no-audio -no-boot-anim >/dev/null 2>&1 &
      id="emulator-$port"
      trap '"$adb" -s "$id" emu kill >/dev/null 2>&1 || true' EXIT
      # Not `adb wait-for-device` without an id: a connected phone also ends
      # that, and the fake location below would then go to the phone.
      started=
      for _ in {1..90}; do
        "$adb" devices | grep -q "^$id" && { started=1; break; }
        sleep 1
      done
      [ -n "$started" ] || { echo "The Android emulator did not start." >&2; exit 1; }
      until [ "$("$adb" -s "$id" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; do sleep 2; done
    fi
    # `emu geo fix` feeds only GPS, which approximate location does not use.
    "$adb" -s "$id" shell appops set com.android.shell android:mock_location allow
    for p in network fused gps; do
      "$adb" -s "$id" shell cmd location providers add-test-provider "$p"
      "$adb" -s "$id" shell cmd location providers set-test-provider-enabled "$p" true
      "$adb" -s "$id" shell cmd location providers set-test-provider-location "$p" --location "$lat,$lon" --accuracy 100
    done
    build apk
    app=build/app/outputs/flutter-apk/app-debug.apk
    "$adb" -s "$id" install -r -g "$app" >/dev/null # -g allows location
    drive "$id" "$app"
    ;;
  phone)
    "$adb" start-server >/dev/null 2>&1
    for _ in 1 2 3 4 5; do # a paired phone reconnects by itself
      id=$("$adb" devices | awk 'NR>1 && $2=="device" && $1 !~ /^emulator-/ {print $1; exit}')
      [ -n "$id" ] && break; sleep 3
    done
    [ -n "$id" ] || { echo "No phone found. Turn on Wireless debugging, on the same Wi-Fi. If it stays away: adb kill-server, then try again." >&2; exit 1; }
    # A separate app, so the Google Play version and its settings stay untouched.
    export ORG_GRADLE_PROJECT_testApp=true
    build apk
    app=build/app/outputs/flutter-apk/app-debug.apk
    "$adb" -s "$id" install -r -g "$app" >/dev/null
    drive "$id" "$app"
    ;;
  *) sed -n '2,13s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
