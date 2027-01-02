#!/bin/bash
# Runs on the CI emulator: installs the test build, opens each screen with sample data, screenshots it.
set -x
APP=com.adityavaidya.chili
mkdir -p shots
# Whatever happens (a hang, the job's time limit), zip what we have so far.
finish() { timeout 30 adb logcat -d -b crash > shots/crash-log.txt 2>/dev/null || true; (cd shots && zip -q -u ../screens.zip * 2>/dev/null) || true; }
trap finish EXIT
A() { timeout 40 adb "$@"; }
adb install -r app/build/outputs/apk/release/app-release.apk
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
# The emulator's launcher sometimes stalls and throws a "not responding" dialog over the app: never show those.
adb shell settings put global hide_error_dialogs 1 || true
adb shell settings put secure anr_show_background 0 || true
adb shell pm grant $APP android.permission.ACCESS_COARSE_LOCATION || true
adb shell pm grant $APP android.permission.ACCESS_FINE_LOCATION || true
clear_dialogs() { timeout 20 adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS > /dev/null 2>&1 || true; }
shoot() {
  local mode=$1 screen=$2
  echo "$(date +%T) $mode $screen" >> shots/progress.txt
  A shell am force-stop $APP
  A shell am start -n $APP/com.adityavaidya.chili.MainActivity --ez demo true --es screen "$screen"
  sleep 14
  clear_dialogs
  sleep 1
  A exec-out screencap -p > "shots/$mode-$screen.png"
  (cd shots && zip -q -u ../screens.zip "$mode-$screen.png" progress.txt) || true
}
# Long screens: the top, then a few swipes down.
scrolled() {
  local mode=$1 screen=$2 n=${3:-4}
  shoot $mode $screen
  read W H < <(adb shell wm size | tail -1 | sed 's/.*: //; s/x/ /')
  for i in $(seq 1 $n); do
    A shell input swipe $((W/2)) $((H*3/4)) $((W/2)) $((H/4)) 600
    sleep 2
    clear_dialogs
    A exec-out screencap -p > "shots/$mode-$screen-scrolled-$i.png"
    (cd shots && zip -q -u ../screens.zip "$mode-$screen-scrolled-$i.png") || true
  done
}
# The emulator itself can die on one screen (its software graphics, not the app). Start it again and carry on.
alive() { [ "$(timeout 15 adb shell echo ok 2>/dev/null | tr -d '\r')" = ok ]; }
revive() {
  alive && return 0
  echo "$(date +%T) the emulator died at $1" >> shots/progress.txt
  pkill -9 -f qemu-system || true; sleep 3
  ("$ANDROID_HOME/emulator/emulator" -port 5554 -avd test -no-window -gpu swiftshader_indirect -noaudio -no-boot-anim -no-snapshot -camera-back none >> shots/emulator.txt 2>&1 < /dev/null 3<&- &)
  for i in $(seq 1 60); do [ "$(timeout 10 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 3; done
  sleep 5
  timeout 90 adb install -r app/build/outputs/apk/release/app-release.apk || true
  A shell settings put global hide_error_dialogs 1; A shell settings put secure anr_show_background 0
  for k in window_animation_scale transition_animation_scale animator_duration_scale; do A shell settings put global $k 0; done
  for k in ACCESS_COARSE_LOCATION ACCESS_FINE_LOCATION READ_CALENDAR; do A shell pm grant $APP android.permission.$k; done
}
# Only the switches, for work on those.
if [ "$GITHUB_REF_NAME" = claude/project-thread-7cd5ni ]; then . ./try-switches.sh; exit 0; fi
# One thread's own screens instead of all of them: shots-<thread>.txt, each line "<name> <dark|light> <tab> <open|-> [swipes] [small]".
LIST=""
[ "$GITHUB_REF_NAME" = claude/project-thread-m6ld3z ] && LIST=shots-friends.txt
if [ -n "$LIST" ] && [ -f "$LIST" ]; then
  snap() { A exec-out screencap -p > "shots/$1.png"; [ -s "shots/$1.png" ] || rm -f "shots/$1.png"; }
  while read -r name look tab open swipes size <&3; do
    [ -z "$name" ] && continue
    echo "$(date +%T) $name" >> shots/progress.txt
    if [ "$size" = small ]; then A shell wm size 1080x1920; A shell wm density 480; else A shell wm size reset; A shell wm density reset; fi
    A shell am force-stop $APP
    A shell am start -n $APP/com.adityavaidya.chili.MainActivity --ez demo true --es tab "$tab" --es look "$look" --es open "$open" --ez maps $([ "${name%-map}" != "$name" ] && echo true || echo false)
    # What the phone says and how its memory goes while the page comes up: kept only when the emulator dies on it.
    timeout 60 adb logcat -v time -T 1 > "shots/log-$name.txt" 2>/dev/null & LOG=$!
    for t in 1 2 3 4 5 6; do timeout 6 adb shell "echo; date +%T; grep -E 'MemFree|MemAvail|SwapFree' /proc/meminfo; top -b -n 1 -m 4 -q -o PID,%CPU,RES,ARGS" >> "shots/mem-$name.txt" 2>&1; sleep 0.7; done
    clear_dialogs
    snap "$name"
    read W H < <(timeout 20 adb shell wm size | tail -1 | sed 's/.*: //; s/x/ /')
    if [ -n "$H" ]; then for i in $(seq 1 ${swipes:-0}); do A shell input swipe $((W/2)) $((H*3/4)) $((W/2)) $((H/4)) 600; sleep 2; snap "$name-$i"; done; fi
    kill $LOG 2>/dev/null; if alive; then rm -f "shots/log-$name.txt" "shots/mem-$name.txt"; fi
    revive "$name"
    (cd shots && zip -q -u ../screens.zip *.png *.txt) || true
  done 3< "$LIST"
  A logcat -d '*:E' | tail -400 > shots/errors-log.txt || true
  exit 0
fi
adb shell pm grant $APP android.permission.READ_CALENDAR || true
# The pages of the 1.3.6 copy: one a line in screens.txt, as "mode size name seconds extras". A branch can ask for its own pages alone.
PAGES=screens.txt
[ "$GITHUB_REF_NAME" = claude/project-thread-xrrh8f ] && [ -s shots-passport.txt ] && PAGES=shots-passport.txt
if [ -s "$PAGES" ]; then
  while read -r mode size name wait extras; do
    [ -z "$mode" ] || [ "${mode#\#}" != "$mode" ] && continue
    echo "$(date +%T) $mode $size $name" >> shots/progress.txt
    adb shell cmd uimode night $([ "$mode" = dark ] && echo yes || echo no) < /dev/null
    if [ "$size" = small ]; then adb shell wm size 1080x1920 < /dev/null; adb shell wm density 480 < /dev/null; else adb shell wm size reset < /dev/null; adb shell wm density reset < /dev/null; fi
    # "play-..." is something that moves: the rest is photographed standing still.
    adb shell settings put global animator_duration_scale $([ "${name#play-}" != "$name" ] && echo 1 || echo 0) < /dev/null
    A shell am force-stop $APP < /dev/null
    A shell "am start -n $APP/com.adityavaidya.chili.MainActivity --ez demo true --ei appearance $([ "$mode" = dark ] && echo 2 || echo 1) $extras" < /dev/null
    sleep "$wait"; clear_dialogs < /dev/null; sleep 1
    A exec-out screencap -p < /dev/null > "shots/$mode-$size-$name.png"
    [ -s "shots/$mode-$size-$name.png" ] || rm -f "shots/$mode-$size-$name.png"
    revive "$name" < /dev/null
    (cd shots && zip -q -u ../screens.zip *.png progress.txt) || true
  done < <(grep -v " play-" "$PAGES"; grep " play-" "$PAGES")
  A logcat -d '*:E' | tail -600 > shots/errors-log.txt || true
  exit 0
fi
adb shell cmd uimode night yes
for s in onboard-welcome onboard-bring onboard-rate onboard-rank onboard-reveal onboard-friends onboard-save; do shoot dark $s; done
scrolled dark home
scrolled dark passport 7
scrolled dark friends 4
scrolled dark place 3
for s in log search settings ranking spots map hitlist recommend recommend-pick friend showdown-lobby showdown-swipe showdown-finals showdown-winner hottakes-0 hottakes-1 hottakes-3 hottakes-4 hottakes-5 hottakes-6 hottakes-7; do shoot dark $s; done
adb shell cmd uimode night no
scrolled light home
scrolled light passport 7
for s in log onboard-bring onboard-rate onboard-reveal place settings ranking map hitlist recommend-pick showdown-lobby showdown-swipe hottakes-0; do shoot light $s; done
A logcat -d '*:E' | tail -400 > shots/errors-log.txt || true
