# Kajo

WIP

A macOS attention queue for locally running coding agents.

Claude Code and Codex CLI first.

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

## License

MIT
