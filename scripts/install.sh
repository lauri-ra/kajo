#!/bin/sh
# Builds Kajo and installs it in Applications, replacing the copy there.
set -eu
cd "$(dirname "$0")/.."

app=/Applications/Kajo.app
build=DerivedData/Install
log=$build/build.log

mkdir -p "$build"
echo "Building..."
if ! xcodebuild -project Kajo/Kajo.xcodeproj -scheme Kajo -configuration Release \
    -derivedDataPath "$build" build > "$log" 2>&1; then
    grep -E "error:|BUILD FAILED" "$log" || tail -20 "$log"
    echo "Nothing was installed. Full output: $log"
    exit 1
fi
built=$build/Build/Products/Release/Kajo.app
codesign --verify --deep --strict "$built"

# Wait for the old copy to end, or macOS would bring it forward instead of
# opening the new one.
pkill -x Kajo || true
while pgrep -x Kajo > /dev/null; do sleep 0.2; done

# Moved, not copied, so that macOS knows only one Kajo to open at login.
rm -rf "$app"
mv "$built" "$app"
open "$app"
echo "Installed and opened $app"
