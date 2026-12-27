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
- **Coding agents**: what Claude Code, Codex, Gemini CLI, and Antigravity are working on,
  and when they need approval, have a question, finish, or fail. The ones waiting for you
  come first. Click one to go to its app.

Hover over the island to open music or agents, and swipe sideways to switch between them.
Each activity can be turned off or reordered in Settings, where you can also have Kajo
open at login.

## Install

Requires macOS 15 or later and Xcode 16 or later. This builds Kajo, puts it in
Applications, replacing any copy there, and opens it:

```bash
scripts/install.sh
```

## Develop

```bash
# the app
xcodebuild -project Kajo/Kajo.xcodeproj -scheme Kajo -configuration Debug build

# the core logic, which builds and tests without any UI
cd KajoKit && swift test
```

To run a debug build, which also has a simulator in its menu:

```bash
xcodebuild -project Kajo/Kajo.xcodeproj -scheme Kajo -configuration Debug -derivedDataPath DerivedData build && open DerivedData/Build/Products/Debug/Kajo.app
```

## Setup

- **Apple Music**: macOS asks for permission to control Music the first time. If you said no,
  allow it in System Settings > Privacy & Security > Automation.
- **Volume and brightness**: allow Kajo in System Settings > Privacy & Security >
  Accessibility, so that it can take over the keys. Brightness on a Magic Keyboard works
  without it.
- **Coding agents**: open Settings > Agents in Kajo and choose **Install hooks** for each
  agent you use. Restart sessions that were already open. Codex also needs you to trust
  the hooks: type `/hooks` in Codex and approve Kajo's.

Without a signing certificate, macOS forgets these permissions after each build.
`Kajo/Signing.xcconfig` explains how to use your own.

## Known limits

- Kajo only shows approval requests. You answer them in the agent itself.
- An approval you refuse in Claude Code or Gemini CLI can stay on the island until your
  next prompt, or for ten minutes, because they do not report it. In Codex it stays until
  the turn ends.
- Approval requests from Antigravity rely on how it stores conversations, which is not
  documented. An update can break them.
- Now playing for other apps, brightness, headphone charge, and the name of a Focus rely
  on parts of macOS that Apple does not document. An update can break them.
- Switching directly from one Focus to another is not shown, since macOS does not
  announce it.

## License

MIT
