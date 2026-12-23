# Kajo

WIP

A dynamic island for the Mac. It lives in the menu bar and shows what is going on
around the notch, or at the top edge of a screen without one. A hobby project.

## Features

- **Now playing**: the current track from Apple Music, Spotify, a browser, or another
  app, with artwork, playback buttons, and a progress bar you can drag. Click the artwork
  or title to open the player.
- **Volume and brightness**: replaces the macOS indicators when you press the keys. Both
  are off until you turn them on in Settings.
- **Battery**: plugging in, unplugging, and running low.
- **Headphones**: the charge when Bluetooth headphones connect, and a warning when they
  run low.
- **Focus**: which Focus was turned on or off.
- **Coding agents**: approval requests, questions, completions, and failures from
  Claude Code, with the ones that block an agent first. Codex CLI is planned.

Hover over the island to open music or agents, and swipe sideways to switch between them.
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

- **Apple Music**: macOS asks for permission to control Music the first time. If you said no,
  allow it in System Settings > Privacy & Security > Automation.
- **Volume**: allow Kajo in System Settings > Privacy & Security > Accessibility, so that
  it can take over the volume keys. Brightness needs no permission.
- **Claude Code**: open Settings > Claude Code in Kajo and choose **Install hooks**.

Without a signing certificate, macOS forgets these permissions after each build.
`Kajo/Signing.xcconfig` explains how to use your own.

## Known limits

- Now playing for other apps, brightness, headphone charge, and the name of a Focus rely
  on parts of macOS that Apple does not document. An update can break them.
- Switching directly from one Focus to another is not shown, since macOS does not
  announce it.

## License

MIT
