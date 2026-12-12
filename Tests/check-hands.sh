#!/bin/bash
# All observations are synthetic. No AVCaptureSession is opened.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d "${TMPDIR:-/tmp}/NoelHands.XXXXXX")"
trap 'rm -rf "$out"' EXIT

xcrun clang -std=c11 -Wall -Werror -O2 -ISources Tests/HandPose.c -lm -o "$out/pose"
"$out/pose"
xcrun clang -std=c11 -Wall -Werror -O2 -ISources Tests/TouchShape.c -lm -o "$out/touch"
"$out/touch"

sdk="$(xcrun --sdk macosx --show-sdk-path)"
support="$sdk/System/iOSSupport"
common=(-Wall -Werror -O2 -fobjc-arc -ISources)
catalyst=(-isysroot "$sdk" -iframework "$support/System/Library/Frameworks" -isystem "$support/usr/include")
xcrun clang "${common[@]}" "${catalyst[@]}" -target "$(uname -m)-apple-ios27.1-macabi" \
  Tests/HandCamera.m -L "$support/usr/lib" -framework Foundation -framework UIKit -framework Vision \
  -framework QuartzCore -framework CoreGraphics -framework CoreMedia -framework AVFoundation -o "$out/camera"
"$out/camera"

# With only the command line tools installed the Mac SDK's iOSSupport
# headers still permit a compile-only check of the arm64 iOS code path.
if ios="$(xcrun --sdk iphoneos --show-sdk-path 2>/dev/null)"; then
    target=(-isysroot "$ios")
else
    # CoreImage's iOS-only declarations reference legacy OpenGLES classes
    # omitted from the Mac SDK. This app never uses those classes.
    mkdir "$out/OpenGLES"
    printf '@class EAGLContext, EAGLSharegroup;\n' > "$out/OpenGLES/EAGL.h"
    target=("${catalyst[@]}" -isystem "$out" -Wno-incompatible-sysroot)
    echo "Using macOS iOSSupport headers for iOS compile-only check"
fi
xcrun clang "${common[@]}" "${target[@]}" -target arm64-apple-ios27.1 \
  -c Sources/HeadCamera.m -o "$out/HeadCamera.o"
echo "PASS iOS arm64 object compilation"
