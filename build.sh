#!/bin/sh
# Build build/office-focus-listener from source with the Xcode command-line tools.
set -eu
ROOT="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$ROOT/build"
OUT="$ROOT/build/office-focus-listener"
clang -Wall -Wextra -Wno-unused-parameter -Werror -fobjc-arc -O2 \
  "$ROOT/src/office-focus-listener.m" \
  -framework AppKit -framework CoreGraphics -framework IOKit -framework Network -framework Security \
  -o "$OUT"
codesign --force --sign - --identifier local.office-focus-listener "$OUT" 2>/dev/null
codesign --verify --strict "$OUT"
echo "built: $OUT"
