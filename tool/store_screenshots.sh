#!/bin/bash
# Takes the screenshots for Google Play and the website: the app on canned rain
# (integration_test/store_demo.dart) in all four languages, on its own
# read-only emulator. Then run `python3 website/graphics.py`.
#
#   tool/store_screenshots.sh [emulator name]      # default: Pixel_10
#   LANGUAGES=nl-NL tool/store_screenshots.sh      # only some of them
#   SLOW=2 tool/store_screenshots.sh               # longer pauses, on a busy computer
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

sleep() { command sleep $(($1 * ${SLOW:-1})); }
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
# The sky stands still: every picture shows the same moment of it, and the taps
# below can read the screen.
a shell settings put global transition_animation_scale 0
a install -r -g build/app/outputs/flutter-apk/app-release.apk

demo() { a shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
shot() {
  demo enter
  demo clock -e hhmm "$(a shell date +%H%M | tr -d '\r')"
  demo network -e wifi show -e level 4 -e fully true
  demo network -e mobile hide
  demo battery -e level 90 -e plugged false
  a shell cmd statusbar send-disable-flag notification-icons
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
    xy=$(a shell cat /sdcard/u.xml | grep -oE "(text|content-desc|tooltip-text)=\"$1[^>]*bounds=\"[^\"]+\"" | head -1 \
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

# The emulator can be slow or miss a tap: tries [what...] again until it works.
retry() {
  for _ in 1 2 3 4; do "$@" && return; done
  shot problem
  echo "Failed: $*, see $out/problem.png" >&2
  exit 1
}
has_widget() { a shell dumpsys appwidget | sed -n '/^Widgets:/,/^Hosts:/p' | grep "$app" >/dev/null; }
# Puts the widget on the home screen, from the app's settings. A change of
# language often takes it away.
add_widget() {
  has_widget && return
  start
  a shell input tap 973 227; sleep 3
  a shell input tap 540 1230; sleep 5
  a shell input tap 780 2256; sleep 5
  has_widget
}
# The forecast, with tomorrow open.
open_tomorrow() { start; a shell input swipe 540 2200 540 500 600; tap "$tomorrow"; }
# The first notification, and opened: then it starts with the name of the app.
open_alert() {
  a shell cmd statusbar collapse
  start
  # Android's advice to set a screen lock can stand above it.
  local advice
  advice=$(a shell dumpsys notification --noredact | sed -nE 's/.*key=(0\|android\|2345\|[^ ]*): .*/\1/p' | head -1) || true
  [ -z "$advice" ] || a shell "cmd notification snooze --for 86400000 '$advice'" >/dev/null
  a shell cmd statusbar expand-notifications; sleep 3
  a shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 || true
  a shell cat /sdcard/u.xml | grep -oE 'text="(Open Rain|Utrecht: )' | head -1 | grep "Open Rain" >/dev/null
}

# The widget has no background, so it needs a wallpaper to be seen on.
set_wallpaper() {
  local id
  a shell content call --uri content://media --method scan_file --arg /sdcard/Pictures/wallpaper.png >/dev/null
  id=$(a shell content query --uri content://media/external/images/media --projection _id:_display_name \
    | sed -nE 's/.*_id=([0-9]+), _display_name=wallpaper.png.*/\1/p' | tail -1)
  a shell am start -a android.intent.action.ATTACH_DATA -c android.intent.category.DEFAULT -t image/png \
    -d "content://media/external/images/media/$id" --grant-read-uri-permission >/dev/null
  tap Photos && tap "Just once" && tap "SET WALLPAPER"
}

a push website/wallpaper.png /sdcard/Pictures/wallpaper.png >/dev/null
retry set_wallpaper; sleep 4
set_clock
notifications revoke
start  # the first start is slow

for language in ${LANGUAGES:-nl-NL en-GB de-DE fr-FR}; do
  l=${language%-*}
  case $l in
    en) tomorrow=Tomorrow enlarge='Enlarge map' ;;
    fr) tomorrow=Demain enlarge='Agrandir la carte' ;;
    de) tomorrow=Morgen enlarge='Größere Karte' ;;
    *) tomorrow=Morgen enlarge='Kaart groter maken' ;;
  esac
  a shell cmd statusbar collapse
  a shell cmd locale set-device-locale "$language"
  sleep 4
  set_clock
  notifications revoke
  a shell cmd uimode night no >/dev/null
  retry add_widget
  set_clock
  start; shot "$l-main"
  retry tap "$enlarge"; sleep 2
  # The chart at the top, with the map that it moves under it. Slowly, or it
  # would scroll on, and beside the cards: on the chart it would move the radar.
  a shell input swipe 21 1500 21 490 6000; sleep 10; shot "$l-map"
  retry open_tomorrow; sleep 2; shot "$l-forecast"
  # The widget is on the last page.
  a shell input keyevent HOME; sleep 3; a shell input swipe 900 1100 150 1100 250; sleep 6; shot "$l-widget"
  a shell cmd uimode night yes >/dev/null
  start; shot "$l-dark"
  a shell cmd uimode night no >/dev/null
  notifications grant
  set_clock
  retry open_alert; shot "$l-alert"
done
