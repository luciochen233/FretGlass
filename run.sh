#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")"
bundle="$PWD/.build/FretGlass.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"

swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
cp "$bin_dir/FretGlass" "$bundle/Contents/MacOS/FretGlass"
cp Info.plist "$bundle/Contents/Info.plist"
cp AppAssets/lucio-app-icon.icns "$bundle/Contents/Resources/"
ditto "$bin_dir/FretGlass_FretGlass.bundle" "$bundle/Contents/Resources/FretGlass_FretGlass.bundle"
codesign --force --sign - "$bundle"
open "$bundle"
