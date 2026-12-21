#!/bin/bash
# Build private, portable apps without installing a preference pane or login item.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcodebuild -project jitouch/Jitouch/Jitouch.xcodeproj -target Jitouch \
    -configuration Release ARCHS="$(uname -m)" MACOSX_DEPLOYMENT_TARGET=12.0 \
    CODE_SIGNING_ALLOWED=NO PRODUCT_BUNDLE_IDENTIFIER=local.jitouch.Peer \
    SYMROOT="$PWD/build" OBJROOT="$PWD/build/obj" build > build/xcode.log 2>&1 || {
        tail -40 build/xcode.log >&2
        exit 1
    }

umask 077
out=$(mktemp -d "$PWD/build/Pair.XXXXXXXX")
mkdir "$out/Sender" "$out/Receiver"
head -c 40 /dev/urandom > "$out/Sender/Jitouch.pair"
cp "$out/Sender/Jitouch.pair" "$out/Receiver/Jitouch.pair"
for role in send receive; do
    folder=Sender
    if [[ "$role" == receive ]]; then folder=Receiver; fi
    app="$out/$folder/Jitouch $folder.app"
    ditto build/Release/Jitouch.app "$app"
    # Separate approval entries even if both roles have been tested on one Mac.
    plutil -replace CFBundleIdentifier -string "local.jitouch.$folder" "$app/Contents/Info.plist"
    plutil -insert JTPeerRole -string "$role" "$app/Contents/Info.plist"
    plutil -replace CFBundleName -string "Jitouch $folder" "$app/Contents/Info.plist"
    codesign --force --sign - --options runtime "$app"
    codesign --verify --strict "$app"
done
printf 'Private pair built in %s\n' "$out"
