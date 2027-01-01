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
  x=""; [ $on = off ] && x="--es off booking,chats,pastPlaces"
  open "friends-$on" "--es tab friends $x"
  open "friend-$on" "--es tab friends --es open friend $x"
  open "past-$on" "--es page past $x"
  A shell input swipe 500 1700 500 500 400; sleep 2; A exec-out screencap -p > "shots/past-$on-down.png"
  open "book-$on" "--es open place $x" "Book"
done
A logcat -d '*:E' | tail -300 > shots/errors-log.txt
