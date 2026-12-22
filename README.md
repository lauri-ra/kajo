# Kajo

WIP

A dynamic island for the Mac. It lives in the menu bar and shows what is going on
around the notch, or at the top edge of a screen without one. A hobby project.

## Features

- **Music**: the current Apple Music track with artwork, playback buttons, and a
  progress bar you can drag.
- **Coding agents**: approval requests, questions, completions, and failures from
  Claude Code, with the ones that block an agent first. Codex CLI is planned.

Hover over the island to open it, and swipe sideways to switch between activities.
Each activity can be turned off or reordered in Settings.

## Build

Requires macOS 15 or later and Xcode 16 or later.

```bash
# the app
xcodebuild -project Kajo/Kajo.xcodeproj -scheme Kajo -configuration Debug build

# the core logic, which builds and tests without any UI
cd KajoKit && swift test
```

## Run

```bash
xcodebuild -project Kajo/Kajo.xcodeproj -scheme Kajo -configuration Debug -derivedDataPath DerivedData build && open DerivedData/Build/Products/Debug/Kajo.app
```

## Setup

- **Music**: macOS asks for permission to control Music the first time. If you said no,
  allow it in System Settings > Privacy & Security > Automation.
- **Claude Code**: open Settings > Claude Code in Kajo and choose **Install hooks**.

## License

MIT
