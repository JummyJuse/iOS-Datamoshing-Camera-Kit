#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
APP=build/CameraIPA/Payload/DatamoshCamera.app
mkdir -p "$APP"
cp CameraTest/Info.plist "$APP/Info.plist"
xcrun --sdk iphoneos clang -arch arm64 -isysroot "$SDK" -miphoneos-version-min=18.0 -O2 -fobjc-arc -fblocks CameraTest/main.m mosh.c -o "$APP/DatamoshCamera" -framework UIKit -framework Foundation -framework AVFoundation -framework AVKit -framework CoreImage -framework CoreVideo -framework CoreMedia -framework CoreGraphics
codesign --force --sign - "$APP"
plutil -lint "$APP/Info.plist"
codesign --verify "$APP"
(cd build/CameraIPA && zip -qr ../DatamoshCamera.ipa Payload)
unzip -t build/DatamoshCamera.ipa
