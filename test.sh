#!/bin/bash
set -euo pipefail

cd -- "$(dirname -- "$0")"
swift_bin="$(xcrun -f swiftc)"
testing_plugins="$(dirname "$swift_bin")/../lib/swift/host/plugins/testing"

# Some standalone Command Line Tools releases need an explicit Swift Testing macro path.
if [[ -f "$testing_plugins/libTestingMacros.dylib" ]]; then
    exec swift test -Xswiftc -plugin-path -Xswiftc "$testing_plugins" "$@"
fi
exec swift test "$@"
