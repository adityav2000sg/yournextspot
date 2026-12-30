#!/bin/zsh
# Sends the simulator given (or the booted one) three alerts about a friend's visit: a good photo, one that never
# answers, and one that's gone. Allow notifications in Chili first, then lock the simulator and look: the first has a
# picture, the other two are words, and none takes more than about six seconds. Tap one: it opens Friends.
#   native/YourNextSpot/scripts/alert-photo-check.sh [simulator id]
set -euo pipefail
sim=${1:-booted}
alert() {  # name, link
  local f=$(mktemp -t chili-alert)
  cat > "$f" <<J
{"Simulator Target Bundle": "com.adityavaidya.chili", "kind": "visit", "visitId": "test", "userId": "test", "photo": "$2",
 "aps": {"alert": {"title": "Sara went to Kinoya", "body": "$1"}, "thread-id": "friends", "sound": "default", "mutable-content": 1}}
J
  xcrun simctl push "$sim" com.adityavaidya.chili "$f"; rm -f "$f"; echo "$(date +%T) sent: $1"
}
alert "Test: with a photo." "https://images.pexels.com/photos/29707927/pexels-photo-29707927.jpeg?w=1200"
sleep 3
alert "Test: the photo never comes." "https://10.255.255.1/none.jpg"
sleep 3
alert "Test: the photo is gone." "https://images.pexels.com/photos/1/none.jpeg"
