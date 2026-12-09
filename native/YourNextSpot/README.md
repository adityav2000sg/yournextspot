# YourNextSpot native (SwiftUI)

Native iPhone app. Light first, follows the system dark mode, uses Apple's system font (SF Pro).
Currently runs on sample data; it will talk to the existing Express API in `server/`.

    brew install xcodegen   # once
    cd native/YourNextSpot && xcodegen && open YourNextSpot.xcodeproj

Launch arguments for screenshots: `-place <id>` (e.g. `-place atlas-bar`, default cicheti), `-tab passport`, `-search`, `-search -q bar`, `-search -cat Coffee`, `-detail`, `-detail -checkin`.
