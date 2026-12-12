#!/bin/bash
# Runs on the CI emulator: installs the test build, opens each screen with sample data, screenshots it.
set -x
APP=com.adityavaidya.chili.debug
mkdir -p shots
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb shell pm grant $APP android.permission.ACCESS_COARSE_LOCATION || true
adb shell pm grant $APP android.permission.ACCESS_FINE_LOCATION || true
shoot() {
  local mode=$1 screen=$2
  adb shell am force-stop $APP
  adb shell am start -W -n $APP/com.adityavaidya.chili.MainActivity --ez demo true --es screen "$screen"
  sleep 14
  adb exec-out screencap -p > "shots/$mode-$screen.png"
}
adb shell cmd uimode night yes
for s in home passport friends place log search settings signin; do shoot dark $s; done
adb shell cmd uimode night no
for s in home passport friends place log; do shoot light $s; done
adb logcat -d -b crash > shots/crash-log.txt || true
adb logcat -d '*:E' | tail -400 > shots/errors-log.txt || true
cd shots && zip -q ../screens.zip *
