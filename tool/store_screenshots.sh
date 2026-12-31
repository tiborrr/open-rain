#!/bin/bash
# Takes the screenshots for Google Play and the website: the app on canned rain
# (integration_test/store_demo.dart) in all four languages, on its own
# read-only emulator. Then run `python3 website/graphics.py`.
#
#   tool/store_screenshots.sh [emulator name]      # default: Pixel_10
#   LANGUAGES=nl-NL tool/store_screenshots.sh      # only some of them
#
# The taps are for a 1080 x 2424 screen. Look at every picture afterwards: the
# background map comes from the internet and can be late.
set -euo pipefail
cd "$(dirname "$0")/.."

sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
port=5580
app=com.casteleijn.openrain
out=build/store/shots
mkdir -p "$out"

a() { "$sdk/platform-tools/adb" -s "emulator-$port" "$@" </dev/null; }

nc -z localhost "$port" 2>/dev/null && { echo "Port $port is in use by another emulator." >&2; exit 1; }
# The emulator has the processor of this computer.
[ "$(uname -m)" = x86_64 ] && platform=android-x64 || platform=android-arm64
tool/flutter build apk --release --target-platform "$platform" --target=integration_test/store_demo.dart
"$sdk/emulator/emulator" -avd "${1:-Pixel_10}" -port "$port" -read-only -no-snapshot -no-window \
  -no-audio -no-boot-anim > build/store/emulator.log 2>&1 &
trap 'a emu kill >/dev/null 2>&1 || true' EXIT
for _ in $(seq 90); do
  [ "$(a shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && booted=1 && break
  sleep 2
done
[ -n "${booted:-}" ] || { echo "The emulator did not start." >&2; exit 1; }
a shell settings put global hide_error_dialogs 1
# A new emulator is busy for a while; taps get lost until it is done.
for _ in $(seq 60); do
  sleep 5
  [ "$(a shell cat /proc/loadavg | cut -d. -f1)" -ge 6 ] || break
done

a shell settings put global auto_time 0
a shell settings put system time_12_24 24
a shell settings put system notification_cooldown_enabled 0  # it shows its own notification
a shell settings put global sysui_demo_allowed 1
a install -r -g build/app/outputs/flutter-apk/app-release.apk

demo() { a shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
shot() {
  demo enter
  demo clock -e hhmm "$(a shell date +%H%M | tr -d '\r')"
  demo network -e wifi show -e level 4 -e fully true
  demo network -e mobile hide
  demo battery -e level 90 -e plugged false
  demo notifications -e visible false
  sleep 1
  a exec-out screencap -p > "$out/$1.png"
  echo "$1"
}
start() { a shell am force-stop "$app"; a shell am start -n "$app/.MainActivity" >/dev/null; sleep 12; }
notifications() { a shell pm "$1" "$app" android.permission.POST_NOTIFICATIONS; }
# Taps the first text or label that starts with $1, as soon as it is there.
tap() {
  local xy=
  for _ in $(seq 10); do
    sleep 2
    a shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 || true
    xy=$(a shell cat /sdcard/u.xml | grep -oE "(text|content-desc)=\"$1[^>]*bounds=\"[^\"]+\"" | head -1 \
      | grep -oE '\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]' | tr '][,' '   ' | awk '{print int(($1+$3)/2), int(($2+$4)/2)}') || true
    [ -z "$xy" ] || break
  done
  # shellcheck disable=SC2086
  [ -n "$xy" ] && a shell input tap $xy
}
# 15:10 in the Netherlands, so that the rain starts at 15:35.
set_clock() {
  a shell cmd alarm set-time "$(python3 -c "import datetime as d; n = d.datetime.now(d.timezone.utc)
print(int(n.replace(hour=14, minute=10, second=10).timestamp() * 1000))")" >/dev/null
}

# Put the widget on the home screen, from the app's settings.
set_clock
a shell cmd locale set-device-locale en-GB
sleep 4
notifications revoke
start; start  # the first start is slow
a shell input tap 973 227; sleep 2
a shell input tap 540 1230
tap "Add to home screen" || { shot problem; echo "Could not add the widget, see $out/problem.png" >&2; exit 1; }
sleep 6

for language in ${LANGUAGES:-nl-NL en-GB de-DE fr-FR}; do
  l=${language%-*}
  case $l in en) tomorrow=Tomorrow ;; fr) tomorrow=Demain ;; *) tomorrow=Morgen ;; esac
  a shell cmd statusbar collapse
  a shell cmd locale set-device-locale "$language"
  sleep 4
  set_clock
  notifications revoke
  a shell cmd uimode night no >/dev/null
  start; shot "$l-main"
  a shell input tap 957 868; sleep 4; shot "$l-map"
  # The forecast, with tomorrow open.
  start; a shell input swipe 540 2200 540 500 600; sleep 1; a shell input swipe 540 2200 540 1300 900
  tap "$tomorrow"; sleep 1; a shell input swipe 540 2000 540 1700 900; sleep 2; shot "$l-forecast"
  a shell input keyevent HOME; sleep 2; shot "$l-widget"
  a shell cmd uimode night yes >/dev/null
  start; shot "$l-dark"
  a shell cmd uimode night no >/dev/null
  notifications grant
  start
  a shell cmd statusbar expand-notifications; sleep 2
  a shell input tap 960 712; sleep 1; shot "$l-alert"
done
