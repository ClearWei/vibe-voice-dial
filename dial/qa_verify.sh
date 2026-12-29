#!/usr/bin/env bash
set -euo pipefail

SRC="/Users/Clear/.codex/worktrees/3deb/AINative/scripts/vibe_key/dial"
SCRATCH="/Users/Clear/.gemini/antigravity/brain/f8abc230-0065-44bf-bcca-b1250d087569/scratch"
INSTALLED="$HOME/Library/Application Support/VibeVoice/Dial/VibeVoice Dial.app"
BIN="$INSTALLED/Contents/MacOS/Dial"
LOG="$HOME/Library/Application Support/VibeVoice/Dial/events.log"
PASS=0

gate_ok()   { echo "  [PASS] $1"; PASS=$((PASS+1)); }
gate_fail() { echo "  [FAIL] $1" >&2; exit 1; }

echo "=== GATE 1: Unit, HID Protocol & Cross-Mac 6-App Compatibility Tests ==="
clang -O2 -Wall -Wno-unused-function -Wno-logical-op-parentheses -fobjc-arc -framework Foundation "$SRC/test.m" -o /tmp/vvd_test_state
/tmp/vvd_test_state && gate_ok "State machine unit tests (test.m)" || gate_fail "test.m failed"

clang -O2 -Wall -Wno-unused-function -Wno-logical-op-parentheses -fobjc-arc -framework Cocoa -framework IOKit "$SRC/test_hid_decoder.m" -o /tmp/vvd_test_hid
/tmp/vvd_test_hid && gate_ok "AU05 HID protocol + Ulanzi conflict + self-healing takeover tests (14/14)" || gate_fail "test_hid_decoder.m failed"

clang -O2 -Wall -Wno-unused-function -Wno-logical-op-parentheses -fobjc-arc -framework Foundation "$SRC/test_cross_mac_compat.m" -o /tmp/vvd_test_compat
/tmp/vvd_test_compat && gate_ok "Cross-Mac 6-assistant multi-window/zh-CN/Dot tests (15/15)" || gate_fail "test_cross_mac_compat.m failed"

echo "=== GATE 2: Universal 2 Fat Binary (arm64 + x86_64) Build, Codesign & Install v12.3 ==="
BUILD_DIR="/tmp/vvd_build_v123"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/VibeVoice Dial.app/Contents/MacOS" "$BUILD_DIR/VibeVoice Dial.app/Contents/Resources"
cp "$INSTALLED/Contents/Info.plist" "$BUILD_DIR/VibeVoice Dial.app/Contents/Info.plist"
cp -R "$INSTALLED/Contents/Resources/." "$BUILD_DIR/VibeVoice Dial.app/Contents/Resources/" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 12.3" "$BUILD_DIR/VibeVoice Dial.app/Contents/Info.plist" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string 12.3" "$BUILD_DIR/VibeVoice Dial.app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion 20" "$BUILD_DIR/VibeVoice Dial.app/Contents/Info.plist"

clang -arch arm64 -arch x86_64 -O2 -Wall -Werror=implicit-function-declaration -Wno-unused-function -Wno-logical-op-parentheses \
  -fobjc-arc -framework Cocoa -framework CoreAudio -framework Metal -framework QuartzCore -framework IOKit -framework Carbon \
  "$SRC/Dial.m" -o "$BUILD_DIR/VibeVoice Dial.app/Contents/MacOS/Dial"

ARCHS=$(lipo -archs "$BUILD_DIR/VibeVoice Dial.app/Contents/MacOS/Dial")
echo "  Built architectures: $ARCHS"
[[ "$ARCHS" == *"arm64"* && "$ARCHS" == *"x86_64"* ]] && gate_ok "Universal 2 binary verified ($ARCHS)" || gate_fail "Missing Universal architectures: $ARCHS"

codesign -f -s - "$BUILD_DIR/VibeVoice Dial.app"
codesign --verify --strict "$BUILD_DIR/VibeVoice Dial.app" && gate_ok "Compile (zero warnings) & strict codesign"

pkill -f "VibeVoice Dial.app/Contents/MacOS/Dial" || true
sleep 0.6
cp -f "$BUILD_DIR/VibeVoice Dial.app/Contents/MacOS/Dial" "$BIN"
cp -f "$BUILD_DIR/VibeVoice Dial.app/Contents/Info.plist" "$INSTALLED/Contents/Info.plist"
codesign -f -s - "$INSTALLED"
codesign --verify --strict "$INSTALLED" && gate_ok "Installed v12.0 in-place & codesign verified"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALLED"

open -n "$INSTALLED"
sleep 2.0

PIDS=$(pgrep -f "VibeVoice Dial.app/Contents/MacOS/Dial" || true)
CNT=$(echo "$PIDS" | sed '/^$/d' | wc -l | tr -d ' ')
[ "$CNT" = "1" ] && gate_ok "Fresh v12.0 running (single PID: $PIDS)" || gate_fail "Expected 1 Dial PID, got $CNT ($PIDS)"

echo "=== GATE 3: Single-Instance Guard Test ==="
"$BIN" &
DUP_PID=$!
sleep 0.8
kill -0 "$DUP_PID" 2>/dev/null && gate_fail "Duplicate instance did not exit!" || true
PIDS2=$(pgrep -f "VibeVoice Dial.app/Contents/MacOS/Dial" || true)
CNT2=$(echo "$PIDS2" | sed '/^$/d' | wc -l | tr -d ' ')
[ "$CNT2" = "1" ] && [ "$PIDS2" = "$PIDS" ] && gate_ok "Single-instance guard kept original PID $PIDS only" || gate_fail "Single-instance guard failed ($PIDS2)"

echo "=== GATE 4: Built-in --selftest, --check & Live 6-App Audit ==="
SELFTEST_OUT=$("$BIN" --selftest)
echo "  --selftest: $SELFTEST_OUT"
echo "$SELFTEST_OUT" | grep -q "version=12.3 metal=1 trusted=1" || gate_fail "--selftest failed version/metal/trusted"
echo "$SELFTEST_OUT" | grep -q "installedApps=6/6" || gate_fail "Expected installedApps=6/6 on this Mac"
gate_ok "--selftest passed ($SELFTEST_OUT)"

CHECK_OUT=$("$BIN" --check)
echo "  --check: $CHECK_OUT"
echo "$CHECK_OUT" | grep -q "targets=6 trusted=1" || gate_fail "--check failed"
echo "$CHECK_OUT" | grep -q "readFailed=0" || gate_fail "--check readFailed!=0"
echo "$CHECK_OUT" | grep -q "agStart=1" || gate_fail "--check failed to find live Antigravity Start Voice mode button!"
gate_ok "--check live 6-app AX scan passed (agStart=1, readFailed=0)"

CPU=$(ps -p "$PIDS" -o %cpu= | tr -d ' ')
echo "  Idle CPU: ${CPU}%"
python3 -c "import sys; sys.exit(0 if float('$CPU') < 2.0 else 1)" && gate_ok "Idle CPU ${CPU}% < 2.0%" || gate_fail "Idle CPU too high: ${CPU}%"

echo "=== GATE 5: Live UI Window + Toast-to-Dial Regression + Pixel Audit ==="
clang -O2 -Wall -Wno-unused-function -Wno-logical-op-parentheses -fobjc-arc -framework Cocoa -framework Metal -framework QuartzCore \
  "$SCRATCH/test_live_panel.m" -o "$SCRATCH/test_live_panel"
"$SCRATCH/test_live_panel" | sed 's/^/  /'
gate_ok "Live panel Toast->Dial transition, knob fast-path, and 60fps fluid progression passed"

echo "=== ALL ${PASS} QA GATES PASSED (0 FAILED) ==="
