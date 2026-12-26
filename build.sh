#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
mkdir -p build
xcrun --sdk iphoneos clang -arch arm64 -isysroot "$SDK" -miphoneos-version-min=18.0 -O2 -fobjc-arc -fblocks -dynamiclib Datamosh.m mosh.c -o build/Datamosh.dylib -install_name @rpath/Datamosh.dylib -framework UIKit -framework AVFoundation -framework AVKit -framework CoreMedia -framework CoreVideo -framework QuartzCore -framework Foundation
codesign --force --sign - build/Datamosh.dylib
file build/Datamosh.dylib
