#!/bin/bash
# Takes the screenshots for Google Play and the website: the app on canned rain
# (integration_test/store_demo.dart) in all four languages. Then run
# `python3 website/graphics.py`.
#
#   tool/store_screenshots.sh
#   LANGUAGES="nl-NL fr-FR" tool/store_screenshots.sh      # only some of them
#
# It uses an emulator of its own, in ~/.cache/open-rain/avd. The first run makes
# it, which takes some minutes more.
#
# Nothing here waits for a fixed time. The app makes each screen ready, checks
# it (the language, the map, the times) and tells when to take the picture. For
# what Android draws, the script waits until the right text is on the screen. A
# picture that fails is tried again, and then the script stops and says why.
set -euo pipefail
cd "$(dirname "$0")/.."

sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
app=com.casteleijn.openrain
out=build/store/shots
mkdir -p "$out"

# The emulator has the processor of this computer.
if [ "$(uname -m)" = x86_64 ]; then
  abi=x86_64 platform=android-x64
else
  abi=arm64-v8a platform=android-arm64
fi
image="system-images/android-37.0/google_apis_playstore_ps16k/$abi"
[ -d "$sdk/$image" ] || { echo "Missing in the Android SDK. Run: sdkmanager \"${image//\//;}\"" >&2; exit 1; }

export ANDROID_AVD_HOME="${XDG_CACHE_HOME:-$HOME/.cache}/open-rain/avd"
avd=open_rain_store
snapshot=ready

a() { "$sdk/platform-tools/adb" -s "emulator-$port" "$@" </dev/null; }
fail() { echo "$*" >&2; exit 1; }
# Tries [what...] until it works, for at most $1 seconds.
within() {
  local end=$((SECONDS + $1))
  shift
  until "$@"; do
    [ "$SECONDS" -lt "$end" ] || return 1
    sleep 0.5
  done
}

# The emulator.

# Our own port, so we never take or stop the emulator of another session.
port=5580
while nc -z localhost "$port" 2>/dev/null || nc -z localhost $((port + 1)) 2>/dev/null; do
  port=$((port + 2))
  [ "$port" -le 5680 ] || fail "No free port for an emulator."
done
emulator=
start_emulator() {
  "$sdk/emulator/emulator" -avd "$avd" -port "$port" -no-window -no-audio -no-boot-anim \
    -no-snapshot-save "$@" > build/store/emulator.log 2>&1 &
  emulator=$!
  within 300 is_booted || fail "The emulator did not start, see build/store/emulator.log."
}
is_booted() {
  kill -0 "$emulator" 2>/dev/null || fail "The emulator stopped, see build/store/emulator.log."
  [ "$(a shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]
}
stop_emulator() {
  [ -n "$emulator" ] || return 0
  a emu kill >/dev/null 2>&1 || true
  wait "$emulator" 2>/dev/null || true
  emulator=
}
trap stop_emulator EXIT

# What is on the screen.

# The middle of the first thing on the screen with the text or id $1, or of the last
# button of the home screen app for "last button".
find_on_screen() {
  a shell "uiautomator dump /sdcard/u.xml >/dev/null 2>&1 && cat /sdcard/u.xml" | python3 -c '
import re, sys
import xml.etree.ElementTree as xml
try: nodes = xml.fromstring(sys.stdin.buffer.read()).iter("node")
except xml.ParseError: sys.exit(1)
if sys.argv[1] == "last button":
    found = [n for n in nodes if n.get("class").endswith(".Button") and "launcher" in n.get("package")][-1:]
else:
    found = [n for n in nodes if sys.argv[1] in (n.get("text"), n.get("content-desc"), n.get("resource-id"))]
if not found: sys.exit(1)
x1, y1, x2, y2 = map(int, re.findall(r"\d+", found[0].get("bounds")))
print((x1 + x2) // 2, (y1 + y2) // 2)' "$1"
}
is_on_screen() { find_on_screen "$1" >/dev/null; }
try_tap() {
  local xy
  xy=$(find_on_screen "$1") || return 1
  # shellcheck disable=SC2086
  a shell input tap $xy
}
tap() { within 30 try_tap "$1" || { echo "There is no \"$1\" on the screen." >&2; return 1; }; }

# The app.

set_clock() {
  local time
  time=$(python3 -c '
import datetime, time, zoneinfo
now = datetime.datetime.now(zoneinfo.ZoneInfo("Europe/Amsterdam"))
print(int(now.replace(hour=15, minute=10, second=10).timestamp() * 1000))')
  a shell cmd alarm set-time "$time" >/dev/null
}
# Just after its start the emulator can be without a network.
is_online() { a shell ping -c 1 -W 2 tiles.openfreemap.org >/dev/null 2>&1; }
# Starts the app for picture $1 in language $2. Sets $text to the text with the
# rain that the picture must show.
show() {
  local id="$RANDOM$RANDOM" answer
  a shell am force-stop "$app"
  set_clock
  within 60 is_online || { echo "The emulator cannot reach the map's server." >&2; return 1; }
  a shell setprop debug.open_rain.store_demo "$1,$2,$id"
  a shell am start -n "$app/.MainActivity" >/dev/null
  answer=$(a shell "timeout 150 logcat -v raw -s flutter -m 1 -e '^STORE_DEMO $id '" | tr -d '\r' | grep '^STORE_DEMO') ||
    { echo "The app gave no answer." >&2; return 1; }
  answer=${answer#STORE_DEMO "$id" }
  case $answer in
    ready*) text=${answer#ready}; text=${text# } ;;
    *) echo "The app says: $answer" >&2; return 1 ;;
  esac
}

has_widget() { a shell dumpsys appwidget | sed -n '/^Widgets:/,/^Hosts:/p' | grep "$app" >/dev/null; }
# A change of language often takes the widget away. Android asks whether the app
# may add it: the last button says yes.
add_widget() { # language
  has_widget && return
  show add-widget "$1" && tap "last button" && within 30 has_widget
}
# The widget is on the last page.
find_widget() {
  is_on_screen "$1" && return
  a shell input swipe 900 1100 150 1100 250
  return 1
}
# After a change of language the home screen can be a little less high, and then
# it squeezes the widget. Its refresh button tells: that is always at the bottom.
has_right_size() {
  local y
  y=$(find_on_screen "$app:id/widget_refresh" | cut -d' ' -f2) || return 1
  [ "$y" -ge 629 ] && [ "$y" -le 637 ] && return
  echo "The widget is squeezed: its button is at $y." >&2
  a shell am force-stop com.google.android.apps.nexuslauncher
  return 1
}
is_alert_open() { is_on_screen "$1" && is_on_screen "Open Rain"; }
# Android's advice to set a screen lock can stand above the alert.
snooze_advice() {
  local advice
  advice=$(a shell dumpsys notification --noredact | sed -nE 's/.*key=(0\|android\|2345\|[^ ]*): .*/\1/p' | head -1) || true
  [ -z "$advice" ] || a shell "cmd notification snooze --for 86400000 '$advice'" >/dev/null
}

# Takes the picture as soon as the screen stands still.
shot() { # name
  local demo="am broadcast -a com.android.systemui.demo -e command"
  a shell "$demo exit; $demo enter; $demo clock -e hhmm 1510
    $demo network -e wifi show -e level 4 -e fully true
    $demo network -e mobile hide
    $demo battery -e level 90 -e plugged false
    cmd statusbar send-disable-flag notification-icons" >/dev/null
  rm -f "$out/$1.png"
  a exec-out screencap > "$out/new.raw"
  within 30 stands_still || { echo "The screen keeps moving." >&2; return 1; }
  to_png "$out/new.raw" "$out/$1.png"
}
stands_still() {
  mv "$out/new.raw" "$out/old.raw"
  sleep 0.5
  a exec-out screencap > "$out/new.raw"
  [ -s "$out/new.raw" ] && cmp -s "$out/old.raw" "$out/new.raw"
}
# Refuses a picture that is black for a large part, such as when the map or the
# whole screen was not drawn: nothing in the app is pure black. And one without
# the Wi-Fi icon, which the status bar sometimes forgets.
to_png() {
  python3 - "$@" <<'PYTHON'
import array, struct, sys, zlib
with open(sys.argv[1], "rb") as file: data = file.read()
width, height = struct.unpack("<2I", data[:8])
pixels = data[16:]
if len(pixels) != width * height * 4: sys.exit("The picture is not complete.")
black = array.array("I", pixels).count(0xFF000000) / (width * height)
if black > 0.1: sys.exit(f"The picture is black for {black:.0%}.")
row = width * 4
icon = [pixels[y * row + x * 4 + 1] for y in range(15, 95) for x in range(885, 932)]
if max(icon) - min(icon) < 100: sys.exit("There is no Wi-Fi icon.")
def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
rows = b"".join(b"\0" + pixels[i:i + row] for i in range(0, len(pixels), row))
with open(sys.argv[2], "wb") as file:
    file.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", width, height, 8, 6, 0, 0, 0))
               + chunk(b"IDAT", zlib.compress(rows, 1)) + chunk(b"IEND", b""))
PYTHON
}

picture() { # screen, language
  local began=$SECONDS night=no permission=revoke
  [ "$1" != dark ] || night=yes
  # With notifications allowed, the app offers no alerts.
  [ "$1" != alert ] || permission=grant
  a shell "cmd statusbar collapse; cmd uimode night $night
    pm $permission $app android.permission.POST_NOTIFICATIONS" >/dev/null
  [ "$1" != widget ] || add_widget "$2" || return 1
  show "$1" "$2" || return 1
  case $1 in
    widget)
      a shell input keyevent HOME
      within 40 find_widget "$text" || { echo "No widget with \"$text\"." >&2; return 1; }
      has_right_size || return 1
      ;;
    alert)
      snooze_advice
      a shell cmd statusbar expand-notifications
      within 30 is_alert_open "$text" || { echo "No open alert with \"$text\"." >&2; return 1; }
      ;;
  esac
  shot "$2-$1" || return 1
  # At 15:15 the texts change.
  [ $((SECONDS - began)) -lt 280 ] || { echo "It took too long." >&2; return 1; }
}

# The first time: makes the emulator, and keeps it as it is when it has started
# and has our settings and wallpaper.

# The widget has no background, so it needs a wallpaper to be seen on.
set_wallpaper() {
  local id
  a push website/wallpaper.png /sdcard/Pictures/wallpaper.png >/dev/null 2>&1
  a shell content call --uri content://media --method scan_file --arg /sdcard/Pictures/wallpaper.png >/dev/null 2>&1
  id=$(a shell content query --uri content://media/external/images/media --projection _id:_display_name \
    | sed -nE 's/.*_id=([0-9]+), _display_name=wallpaper.png.*/\1/p' | tail -1)
  a shell am start -a android.intent.action.ATTACH_DATA -c android.intent.category.DEFAULT -t image/png \
    -d "content://media/external/images/media/$id" --grant-read-uri-permission >/dev/null
  tap Photos && tap "Just once" && tap "SET WALLPAPER"
}
is_quiet() { [ "$(a shell cat /proc/loadavg | cut -d. -f1)" -lt 4 ]; }
# A Pixel 10: website/graphics.py counts on the size of its screen and, for the
# height of the status bar, on its camera. The name gives it that.
avd_config() {
  cat <<INI
AvdId=$avd
PlayStore.enabled=true
abi.type=$abi
disk.dataPartition.size=6G
hw.cpu.arch=${abi%-v8a}
hw.cpu.ncore=4
hw.device.manufacturer=Google
hw.device.name=pixel_10
hw.gpu.enabled=yes
hw.gpu.mode=auto
hw.initialOrientation=portrait
hw.keyboard=yes
hw.lcd.density=420
hw.lcd.height=2424
hw.lcd.width=1080
hw.mainKeys=no
hw.ramSize=2048
image.sysdir.1=$image/
tag.id=google_apis_playstore
target=android-37.0
INI
}
# Changes when the emulator has to be made again.
version() { { avd_config; cat website/wallpaper.png; } | cksum; }
make_emulator() {
  echo "Making the emulator (once)"
  rm -rf "$ANDROID_AVD_HOME"
  mkdir -p "$ANDROID_AVD_HOME/$avd.avd"
  printf '%s\n' "path=$ANDROID_AVD_HOME/$avd.avd" target=android-37.0 > "$ANDROID_AVD_HOME/$avd.ini"
  avd_config > "$ANDROID_AVD_HOME/$avd.avd/config.ini"
  start_emulator -no-snapshot
  # A new emulator is busy for some minutes.
  sleep 30
  within 600 is_quiet || fail "The new emulator stays busy."
  # No moving pictures, no notifications of its own, and the time is ours.
  a shell "settings put global hide_error_dialogs 1
    settings put global auto_time 0
    settings put global auto_time_zone 0
    cmd alarm set-timezone Europe/Amsterdam
    settings put system time_12_24 24
    settings put system notification_cooldown_enabled 0
    settings put global sysui_demo_allowed 1
    settings put global window_animation_scale 0
    settings put global transition_animation_scale 0
    settings put global animator_duration_scale 0" >/dev/null
  set_wallpaper || fail "Could not set the wallpaper."
  a shell input keyevent HOME
  within 120 is_quiet || true
  a emu avd snapshot save "$snapshot" | grep -q OK || fail "Could not save the emulator."
  stop_emulator
  version > "$ANDROID_AVD_HOME/version"
}

[ "$(cat "$ANDROID_AVD_HOME/version" 2>/dev/null)" = "$(version)" ] || make_emulator
echo "Building"
tool/flutter build apk --release --target-platform "$platform" \
  --target=integration_test/store_demo.dart > build/store/build.log 2>&1 ||
  { tail -40 build/store/build.log >&2; exit 1; }
start_emulator -read-only -snapshot "$snapshot"
a install -r -g build/app/outputs/flutter-apk/app-release.apk >/dev/null

count=0
for language in ${LANGUAGES:-nl-NL en-GB de-DE fr-FR}; do
  a shell cmd locale set-device-locale "$language"
  for screen in main map forecast widget dark alert; do
    for try in 1 2 3; do
      if picture "$screen" "${language%-*}"; then
        echo "${language%-*}-$screen"
        count=$((count + 1))
        continue 2
      fi
      echo "Picture ${language%-*}-$screen failed, try $try of 3" >&2
      a exec-out screencap -p > "$out/problem.png" || true
    done
    fail "No picture ${language%-*}-$screen. The last screen: $out/problem.png"
  done
done
rm -f "$out"/*.raw "$out/problem.png"
echo "$count pictures in $out, in $SECONDS seconds. Look at every one."
