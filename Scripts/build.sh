#!/bin/bash
source "$(dirname "$0")/common.sh"
app="$PWD/拾空.app"
mkdir -p "$app/Contents/"{MacOS,Resources} .build/AppIcon.iconset
xcrun swift Scripts/Icon.swift
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp Resources/Info.plist "$app/Contents/"
cp Vendor/zstd/LICENSE "$app/Contents/Resources/Zstandard-LICENSE.txt"
xcrun swiftc "${flags[@]}" Sources/*.swift -o .build/Shikong
install -m 755 .build/Shikong "$app/Contents/MacOS/Shikong"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=1 "$app"
printf 'Built %s\n' "$app"
