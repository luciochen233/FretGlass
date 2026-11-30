#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")"
bundle="$PWD/.build/Trackpad Strings.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"

swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
cp "$bin_dir/TrackpadStrings" "$bundle/Contents/MacOS/TrackpadStrings"
cp Info.plist "$bundle/Contents/Info.plist"
cp AppAssets/lucio-app-icon.icns "$bundle/Contents/Resources/"
ditto "$bin_dir/TrackpadStrings_TrackpadStrings.bundle" "$bundle/Contents/Resources/TrackpadStrings_TrackpadStrings.bundle"
codesign --force --sign - "$bundle"
open "$bundle"
