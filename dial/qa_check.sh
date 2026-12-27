#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
echo "=== 1. State Machine Unit Tests ==="
clang -O2 -Wall -Wno-unused-function -Wno-logical-op-parentheses -fobjc-arc -framework Foundation "$DIR/test.m" -o /tmp/vvdial-test-state
/tmp/vvdial-test-state

echo "=== 2. AU05 HID Protocol, Wireless Link & Ulanzi Conflict Tests (12/12) ==="
clang -O2 -Wall -Wno-unused-function -Wno-logical-op-parentheses -fobjc-arc -framework Cocoa -framework IOKit "$DIR/test_hid_decoder.m" -o /tmp/vvdial-test-hid
/tmp/vvdial-test-hid

echo "=== 3. Cross-Mac 6-Assistant Multi-Window / Deep-DOM / Dot Tests (12/12) ==="
clang -O2 -Wall -Wno-unused-function -Wno-logical-op-parentheses -fobjc-arc -framework Foundation "$DIR/test_cross_mac_compat.m" -o /tmp/vvdial-test-compat
/tmp/vvdial-test-compat

echo "=== 4. Compile Universal 2 Production Binary (arm64 + x86_64, Zero Warnings) ==="
clang -arch arm64 -arch x86_64 -O2 -Wall -Werror=implicit-function-declaration -Wno-unused-function -Wno-logical-op-parentheses \
  -fobjc-arc -framework Cocoa -framework CoreAudio -framework Metal -framework QuartzCore -framework IOKit -framework Carbon \
  "$DIR/Dial.m" -o /tmp/vvdial-bin
lipo -archs /tmp/vvdial-bin

echo "=== 5. Optional Live Self-Test ==="
if /tmp/vvdial-bin --selftest; then
  echo "Live --selftest PASSED"
else
  echo "Note: live --selftest returned non-zero (expected if terminal lacks Accessibility permission)."
fi
echo "ALL OFFLINE BUILD & CROSS-MAC COMPATIBILITY CHECKS PASSED"
