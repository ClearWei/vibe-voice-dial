#import <Cocoa/Cocoa.h>
#import <assert.h>
#import <stdio.h>
#import "State.h"

// Minimal stubs to unit-test AU05HID.h protocol, TEA crypto, and key rising-edge dedupe in isolation.
static int au05BatteryPct = -1;
static BOOL au05Charging = NO;
static NSMutableArray<NSNumber *> *gEvents;
static NSMutableArray<NSString *> *gLogs;
static int gStateChanges = 0;

static void au05OnInput(Input key) { [gEvents addObject:@(key)]; }
static void au05OnStateChanged(void) { gStateChanges++; }
static void au05Log(NSString *line) { [gLogs addObject:line]; }

#import "AU05HID.h"

static void injectReport(const uint8_t plain[64]) {
    uint8_t enc[64] = {0}, rep[64] = {0};
    au05TeaEncrypt(enc, plain);
    rep[0] = 0x55;
    memcpy(rep + 1, enc, 63);
    au05OnReport(NULL, kIOReturnSuccess, NULL, kIOHIDReportTypeInput, 0x55, rep, 64);
}

int main(void) { @autoreleasepool {
    gEvents = [NSMutableArray array];
    gLogs = [NSMutableArray array];

    // 1. TEA roundtrip
    uint8_t src[64] = {0}, enc[64] = {0}, dec[64] = {0};
    for (int i = 0; i < 64; i++) src[i] = (uint8_t)(i * 7 + 3);
    au05TeaEncrypt(enc, src);
    assert(memcmp(src, enc, 64) != 0);
    au05TeaDecrypt(dec, enc);
    assert(memcmp(src, dec, 64) == 0);

    // 2. Auth reply validation (including dongle 0x06 reply flag in dec[3] & 0x10)
    gHidAuthNonce = 0xAABBCCDD;
    gHidAuthed = NO;
    gHidTakenOver = NO;
    gStudioRunningCached = NO;
    gHidNoTakeoverFlag = NO;
    uint8_t authReply[64] = {0x06, 0x02, 0x05, 0x11, 0x0D};
    uint32_t xored = gHidAuthNonce ^ kAU05AuthKeys[0x0D];
    memcpy(authReply + 5, &xored, 4);
    injectReport(authReply);
    assert(gHidAuthed == YES);

    // 3. Battery reply parsing
    uint8_t bat[64] = {0x81, 0x01, 0x02, 0x11, 0x42, 0x10, 88, 0, 0, 0, 1, 0};
    injectReport(bat);
    assert(au05BatteryPct == 88 && au05Charging == YES);

    // 4. Button rising-edge dedupe: press (1), duplicate press (1), hold/long-press (2), release (0), second press (1)
    gHidTakenOver = YES;
    gActiveBtnMask = 0;
    [gEvents removeAllObjects];

    uint8_t knobDown[64]   = {0x8B, 0x10, 0x6E, 0x01, 0x03};
    uint8_t knobHold[64]   = {0x8B, 0x10, 0x6E, 0x02, 0x03};
    uint8_t knobUp[64]     = {0x8B, 0x10, 0x6E, 0x00, 0x03};
    injectReport(knobDown);
    injectReport(knobDown); // duplicate down while held -> MUST be ignored!
    injectReport(knobHold); // status=2 hold/long-press -> MUST be ignored!
    assert(gEvents.count == 1 && gEvents[0].intValue == Push);
    injectReport(knobUp);
    assert(gEvents.count == 1);
    injectReport(knobDown); // fresh press after release -> MUST fire!
    assert(gEvents.count == 2 && gEvents[1].intValue == Push);
    injectReport(knobUp);

    // 5. Talk/Confirm/Cancel mapping
    [gEvents removeAllObjects];
    uint8_t talkDown[64] = {0x8B, 0x10, 0x6F, 0x01, 0x00};
    uint8_t talkUp[64]   = {0x8B, 0x10, 0x6F, 0x00, 0x00};
    uint8_t okDown[64]   = {0x8B, 0x10, 0x70, 0x01, 0x01};
    uint8_t okUp[64]     = {0x8B, 0x10, 0x70, 0x00, 0x01};
    uint8_t xDown[64]    = {0x8B, 0x10, 0x71, 0x01, 0x02};
    uint8_t xUp[64]      = {0x8B, 0x10, 0x71, 0x00, 0x02};
    injectReport(talkDown); injectReport(talkUp);
    injectReport(okDown);   injectReport(okUp);
    injectReport(xDown);    injectReport(xUp);
    assert(gEvents.count == 3);
    assert(gEvents[0].intValue == Menu);
    assert(gEvents[1].intValue == Confirm);
    assert(gEvents[2].intValue == Cross);

    // 6. Knob rotation pulses MUST allow back-to-back status=1 without release in between
    [gEvents removeAllObjects];
    uint8_t rotR[64] = {0x8B, 0x10, 0x72, 0x01, 0x04};
    uint8_t rotL[64] = {0x8B, 0x10, 0x73, 0x01, 0x05};
    injectReport(rotR); injectReport(rotR); injectReport(rotR);
    injectReport(rotL); injectReport(rotL);
    assert(gEvents.count == 5);
    assert(gEvents[0].intValue == Right && gEvents[2].intValue == Right);
    assert(gEvents[3].intValue == Left  && gEvents[4].intValue == Left);

    // 7. Link drop / standby clears stuck button mask
    injectReport(knobDown);
    assert((gActiveBtnMask & (1 << 3)) != 0);
    uint8_t linkOff[64] = {0x8B, 0x0B, 0x00};
    injectReport(linkOff);
    assert(gActiveBtnMask == 0);

    // 8. Studio running suppresses forwarding
    [gEvents removeAllObjects];
    gStudioRunningCached = YES;
    injectReport(talkDown); injectReport(talkUp);
    assert(gEvents.count == 0);
    gStudioRunningCached = NO;

    // 9. Lights reply parsing preserves solid brightness & loads lights
    gLightsLoaded = NO;
    gHidNoTakeoverFlag = YES; // read-only check
    uint8_t lights[64] = {0x81, 0x0B, 0x88, 0x11, 0, 0, 2, 7};
    int o3 = 8 + 5 * 3;
    lights[o3] = 1; lights[o3+1] = 10; lights[o3+2] = 2; lights[o3+3] = 20; lights[o3+4] = 20;
    injectReport(lights);
    assert(gLightsLoaded == YES && gOrigLightMode == 2 && gOrigKnobWorkTime == 10 && gOrigKnobSolidBright == 20);

    // 10. Heartbeat reply updates gHidLastHeartbeatRx
    gHidLastHeartbeatRx = 0;
    uint8_t hb[64] = {0x06, 0x01, 0x23, 0x10, 0x01};
    injectReport(hb);
    assert(gHidLastHeartbeatRx > 0);

    // 11. Dongle wireless mic active reply (06 03 0A) tracks gHidMicLinked transitions
    gHidMicLinked = NO;
    uint8_t micOn[64] = {0x06, 0x03, 0x0A, 0x11, 0x01};
    injectReport(micOn);
    assert(gHidMicLinked == YES);
    uint8_t micOff[64] = {0x06, 0x03, 0x0A, 0x11, 0x00};
    injectReport(micOff);
    assert(gHidMicLinked == NO);

    // 12. Ulanzi Studio blocking detection (with vs without legacy .vvdialau05 profile & force takeover)
    gStudioRunningCached = YES;
    gStudioHasDialProfile = NO;
    gForceTakeover = NO;
    assert(au05StudioBlockingWithoutProfile() == YES);
    assert(au05ShouldYieldToStudio() == YES);
    gStudioHasDialProfile = YES;
    assert(au05StudioBlockingWithoutProfile() == NO);
    gStudioHasDialProfile = NO;
    gForceTakeover = YES;
    assert(au05StudioBlockingWithoutProfile() == NO);
    assert(au05ShouldYieldToStudio() == NO);
    gStudioRunningCached = NO;
    gForceTakeover = NO;

    // 13. Self-healing recovery when takeover/hooks echo reports 0 (81 0B 89 10 00 or 81 01 10 10 00),
    // while active echo (81 0B 89 10 01 / 81 01 10 10 03) must NOT trigger false self-heal loop!
    gHidNoTakeoverFlag = NO;
    gHidAuthed = YES;
    gHidTakenOver = YES;
    [gLogs removeAllObjects];
    uint8_t hooksOkEcho[64] = {0x81, 0x0B, 0x89, 0x10, 0x01};
    uint8_t takeOkEcho[64]  = {0x81, 0x01, 0x10, 0x10, 0x03};
    injectReport(hooksOkEcho);
    injectReport(takeOkEcho);
    assert(gLogs.count == 0); // Active echo must NEVER trigger false self-heal loop!

    uint8_t hooksCleared[64] = {0x81, 0x0B, 0x89, 0x10, 0x00};
    injectReport(hooksCleared);
    assert(gHidTakenOver == YES);
    BOOL sawSelfHeal = NO;
    for (NSString *l in gLogs) {
        if ([l rangeOfString:@"self-healing takeover"].location != NSNotFound) sawSelfHeal = YES;
    }
    assert(sawSelfHeal == YES);

    // 14. First waking button press while authed (before takeover flag settles) is never dropped
    gHidTakenOver = NO;
    gActiveBtnMask = 0;
    [gEvents removeAllObjects];
    injectReport(knobDown);
    injectReport(knobUp);
    assert(gHidTakenOver == YES);
    assert(gEvents.count == 1 && gEvents[0].intValue == Push);

    // 15. Idle knob work_time clamps legacy 255 ("always on") back to 10s auto-off
    gOrigKnobWorkTime = 255;
    assert(au05IdleKnobWorkTime() == 10);
    gOrigKnobWorkTime = 0;
    assert(au05IdleKnobWorkTime() == 10);
    gOrigKnobWorkTime = 15;
    assert(au05IdleKnobWorkTime() == 15);

    // 16. Standby notice (0x8B 0x0D 0x01) marks device sleeping (gHidMicLinked=NO) & wake (0x8B 0x0D 0x00) restores link + takeover
    gHidMicLinked = YES;
    gHidAuthed = YES;
    gHidNoTakeoverFlag = NO;
    gHidTakenOver = YES;
    gActiveBtnMask = 1 << 3;
    uint8_t enterStandby[64] = {0x8B, 0x0D, 0x01};
    injectReport(enterStandby);
    assert(gHidMicLinked == NO && gActiveBtnMask == 0);
    uint8_t exitStandby[64] = {0x8B, 0x0D, 0x00};
    injectReport(exitStandby);
    assert(gHidMicLinked == YES && gHidTakenOver == YES);

    printf("HID_DECODER_TESTS_PASSED (16/16)\n");
    return 0;
}}
