#!/bin/bash
# Run on a Mac with Metal. The output directory contains the two 90° example frames.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$(mktemp -d "${TMPDIR:-/tmp}/NoelFolds.XXXXXX")"
cp Resources/*.metal Resources/{pine.bin,sleigh.rgba} "$out/"
xcrun clang -fobjc-arc -Wall -O2 -ISources Tests/FoldedScene.m \
  -framework AppKit -framework MetalKit -framework Metal -framework QuartzCore \
  -framework CoreGraphics -framework CoreText -framework CoreVideo -framework ImageIO \
  -framework Foundation -o "$out/Check"
"$out/Check" "$out"
echo "$out"
