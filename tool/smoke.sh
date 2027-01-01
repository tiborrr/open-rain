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
#   SMOKE_WEATHER=rain,snow tool/smoke.sh ios    several with one build, each with
#                                   its own folder in build/screenshots/
#   SMOKE_WEATHER=live tool/smoke.sh ios         the real Open-Meteo and KNMI
#   SMOKE_LOCATION=53.2,6.5 tool/smoke.sh ios    (for example where it rains)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Utrecht by default: not Amsterdam, which is the app's fallback.
IFS=, read -r lat lon <<<"${SMOKE_LOCATION:-52.0907,5.1214}"

# Before the build: a typing error would only show after minutes.
weather="${SMOKE_WEATHER:-rain}"
# Without `offline`: the test needs a dashboard.
names=$(sed -nE '/^enum CannedWeather/,/^  CannedWeather\(/s/^  ([a-z][a-zA-Z]*)\(.*/\1/p' \
  test/support/canned_weather.dart | grep -vx offline)
unknown=$(tr , '\n' <<<"$weather" | grep -vx -e live -e "$names" | sed 's/^$/(empty)/' || true)
if [ -n "$unknown" ]; then
  echo "Unknown SMOKE_WEATHER:" $unknown. "Use live or some of:" $names >&2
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

# `flutter drive` can start the app too, but would install it once more, which
# takes 20 seconds. We have to install it ourselves, to allow location first.
vm_port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')

drive() { # device. The app waits for us on $vm_port.
  rm -rf build/screenshots.previous
  [ ! -d build/screenshots ] || mv build/screenshots build/screenshots.previous
  echo "Testing"
  for _ in {1..120}; do
    curl -sf -m 2 "http://127.0.0.1:$vm_port/getVersion" >/dev/null && break
    sleep 0.5
  done
  quietly tool/flutter drive --no-pub --driver=test_driver/integration_test.dart \
    --target="$test" --use-existing-app="http://127.0.0.1:$vm_port/" -d "$1"
  # KNMI's trouble does not fail the test, but explains a missing radar.
  grep -oE 'KNMI [^:]*: [0-9]{3} |KNMI radar tiles that failed: [1-9][0-9]*' "$log" | sort | uniq -c || true
  # The app hides a refused request, as it does a failing server.
  if grep 'CannedServer: ' "$log" | sort -u >&2; then
    echo "Failed: the dataset does not know these requests. Full log: $log" >&2
    exit 1
  fi
  echo "Passed. Full log: $log"
  echo "Screenshots:"; find "$PWD/build/screenshots" -name '*.png' | sort
}

sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
adb="$sdk/platform-tools/adb"

start_android() { # device, app id
  "$adb" -s "$1" install -r -g build/app/outputs/flutter-apk/app-debug.apk >/dev/null # -g allows location
  "$adb" -s "$1" forward "tcp:$vm_port" "tcp:$vm_port" >/dev/null
  quietly "$adb" -s "$1" shell am start -n "$2/com.casteleijn.openrain.MainActivity" \
    --ez start-paused true --ez enable-checked-mode true --ez verify-entry-points true \
    --ez disable-service-auth-codes true --ei vm-service-port "$vm_port"
}

device_shell() { "$adb" -s "$id" shell "$@" >>"$log" 2>&1; }

stop_android() { # device, app id
  "$adb" -s "$1" forward --remove "tcp:$vm_port" >/dev/null 2>&1 || true
  "$adb" -s "$1" uninstall "$2" >/dev/null 2>&1 || true
}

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
    bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
    trap 'xcrun simctl uninstall "$id" "$bundle" || true' EXIT
    # A permission only sticks once the app is installed.
    xcrun simctl install "$id" "$app"
    xcrun simctl privacy "$id" grant location "$bundle"
    quietly xcrun simctl launch --terminate-running-process "$id" "$bundle" \
      --start-paused --enable-checked-mode --verify-entry-points \
      --disable-service-auth-codes --vm-service-port="$vm_port"
    drive "$id"
    ;;
  android)
    id=$("$adb" devices | awk '/^emulator-.*device$/ {print $1; exit}')
    app=com.casteleijn.openrain
    if [ -n "$id" ]; then
      trap 'stop_android "$id" "$app"' EXIT
    else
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
    # Just after the start these can fail: "booted" is a little early.
    placed=
    for _ in {1..15}; do
      device_shell appops set com.android.shell android:mock_location allow || { sleep 2; continue; }
      for p in network fused gps; do
        device_shell cmd location providers add-test-provider "$p" &&
          device_shell cmd location providers set-test-provider-enabled "$p" true &&
          device_shell cmd location providers set-test-provider-location "$p" --location "$lat,$lon" --accuracy 100 ||
          { sleep 2; continue 2; }
      done
      placed=1; break
    done
    [ -n "$placed" ] || { echo "Could not set the location of $id. Full log: $log" >&2; exit 1; }
    build apk
    start_android "$id" "$app"
    drive "$id"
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
    app=com.casteleijn.openrain.test
    trap 'stop_android "$id" "$app"' EXIT
    build apk
    start_android "$id" "$app"
    drive "$id"
    ;;
  *) sed -n '2,15s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
