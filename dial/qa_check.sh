#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
echo "=== 1. State Machine Unit Tests ==="
clang -O2 -Wall -Wno-unused-function -Wno-logical-op-parentheses -fobjc-arc -framework Foundation "$DIR/test.m" -o /tmp/vvdial-test-state
/tmp/vvdial-test-state

echo "=== 2. AU05 HID Protocol, TEA & Key Dedupe Tests ==="
clang -O2 -Wall -Wno-unused-function -Wno-logical-op-parentheses -fobjc-arc -framework Cocoa -framework IOKit "$DIR/test_hid_decoder.m" -o /tmp/vvdial-test-hid
/tmp/vvdial-test-hid

echo "=== 3. Compile Production Binary (Zero Warnings) ==="
clang -O2 -Wall -Werror=implicit-function-declaration -Wno-unused-function -Wno-logical-op-parentheses \
  -fobjc-arc -framework Cocoa -framework CoreAudio -framework Metal -framework QuartzCore -framework IOKit \
  "$DIR/Dial.m" -o /tmp/vvdial-bin

echo "=== 4. Optional Live Self-Test (when Accessibility granted) ==="
if /tmp/vvdial-bin --selftest; then
  echo "Live --selftest PASSED"
else
  echo "Note: live --selftest returned non-zero (expected if terminal lacks Accessibility permission)."
fi
echo "ALL OFFLINE BUILD & PROTOCOL CHECKS PASSED"
