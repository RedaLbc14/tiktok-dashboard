# TikTok Rewards Dashboard — Build 1

Application iPhone native SwiftUI reproducing the TikTok Creator Rewards dashboard layout and interactions.

This repository contains the clean **Build 1** source. The normal launch starts with an empty dashboard so each affiliate can enter their own values locally. Historical visual references and private Discord evidence are intentionally kept outside this repository.

## Build

Open `RewardsDashboard.xcodeproj` in Xcode, select the `RewardsDashboard` scheme and an iOS Simulator, then run with **⌘R**.

Command-line build:

```sh
xcodebuild -project RewardsDashboard.xcodeproj \
  -scheme RewardsDashboard \
  -sdk iphonesimulator \
  -configuration Debug \
  -derivedDataPath /tmp/TikTokDashboard-DerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

The app has no network dependency and stores user-entered values locally. A November reference demo remains available only when launched with the explicit `-november-demo` argument; it is not shown during a normal launch.

## Requirements

- Xcode with iOS 17 SDK or newer
- SwiftUI / iOS 17+

