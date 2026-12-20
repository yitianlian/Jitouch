#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcrun clang -fobjc-arc -Wall -Werror -mmacosx-version-min=12.0 tests/PeerTests.m \
    -framework Foundation -framework Network -framework Security -o build/peer-tests
build/peer-tests
build/peer-tests --mismatch
src=jitouch/Jitouch
xcrun clang -mmacosx-version-min=12.0 -Wno-deprecated-declarations -Wno-strict-prototypes \
    -include "$src/Jitouch_Prefix.pch" tests/TapTests.m \
    "$src"/{CursorView,CursorWindow,GestureView,GestureWindow,JitouchAppDelegate,KeyUtility,Settings,SizeHistory}.m \
    -framework Cocoa -framework Carbon -framework IOKit -framework ScriptingBridge \
    -F/System/Library/PrivateFrameworks -framework MultitouchSupport -o build/tap-tests
build/tap-tests
