#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")"
bundle="$PWD/.build/Trackpad Strings.app"
mkdir -p "$bundle/Contents/MacOS"

swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
cp "$bin_dir/TrackpadStrings" "$bundle/Contents/MacOS/TrackpadStrings"
cp Info.plist "$bundle/Contents/Info.plist"
codesign --force --sign - "$bundle"
open "$bundle"
