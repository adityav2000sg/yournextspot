#!/bin/bash
# The features the server can switch off (core/Switches.kt), on and off, on the CI emulator. Called by screens.sh, which has A, snap's folder and the zip.
# First the real server: opened as anybody would, with no account, the answer has to be written down.
A shell pm clear $APP; A shell am start -n $APP/com.adityavaidya.chili.MainActivity; sleep 15
timeout 20 adb root; sleep 4; timeout 20 adb wait-for-device
A shell "cat /data/data/$APP/shared_prefs/chili.defaults.xml" | grep switches > shots/kept-answer.txt
# tap <words>: presses whatever says that.
tap() {
  A shell uiautomator dump /sdcard/u.xml > /dev/null; A exec-out cat /sdcard/u.xml > u.xml
  read -r x y < <(python3 - "$1" <<'P'
import re,sys
s=open('u.xml',encoding='utf8').read()
for m in re.finditer(r'<node[^>]*>',s):
    n=m.group(0)
    if f'text="{sys.argv[1]}"' in n or f'content-desc="{sys.argv[1]}"' in n:
        a=list(map(int,re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',n).groups())); print((a[0]+a[2])//2,(a[1]+a[3])//2); break
P
)
  [ -n "$x" ] && A shell input tap "$x" "$y" || { echo "nothing says $1 in $2" >> shots/progress.txt; cp u.xml "shots/$2.xml"; }
}
open() { # name, extras, words to press
  A shell am force-stop $APP
  A shell "am start -n $APP/com.adityavaidya.chili.MainActivity --ez demo true --ez maps false --es look dark $2"
  sleep 9; clear_dialogs; [ -n "$3" ] && { tap "$3" "$1"; sleep 4; }
  A exec-out screencap -p > "shots/$1.png"
}
for on in on off; do
  # Not called x: tap reads a place on the screen into that.
  off=""; [ $on = off ] && off="--es off booking,chats,pastPlaces,trips,pickForMe"
  open "friends-$on" "--es tab friends $off"
  open "friend-$on" "--es tab friends --es open friend $off"
  open "past-$on" "--es page past $off"
  A shell input swipe 500 1700 500 500 400; sleep 2; A exec-out screencap -p > "shots/past-$on-down.png"
  open "book-$on" "--es open place $off" "Book"
  # Planning a trip: asked for, then back out of it, with the trips already made still there.
  open "make-$on" "--es tab trips --es tripsMade many --es tripAccess yes --es make Italy $off"
  A shell input keyevent KEYCODE_BACK; sleep 3; A exec-out screencap -p > "shots/trips-$on.png"
  open "trip-$on" "--es tab trips --es tripsMade one --es tripAccess yes --es page trip $off"
  # Pick for me: on Find a spot, and on Search.
  open "find-$on" "--es open explore $off"; A shell uiautomator dump /sdcard/u.xml > /dev/null; A exec-out cat /sdcard/u.xml > "shots/find-$on.xml"
  open "search-$on" "--es open search $off"
done
# Your past's "Add a place by hand" opens Search, and the log link opens Log it.
open past-hand "--es page past"; A shell input swipe 500 1700 500 500 400; sleep 2; tap "Add a place by hand" past-hand; sleep 4; A exec-out screencap -p > shots/past-hand.png
# Pick for me itself.
open pick "--es open surprise"; sleep 6; A exec-out screencap -p > shots/pick.png
open home "--es tab home"; A shell am start -a android.intent.action.VIEW -d yournextspot://log $APP; sleep 6; A exec-out screencap -p > shots/log-link.png
A logcat -d '*:E' | tail -300 > shots/errors-log.txt
