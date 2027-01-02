#import <IOKit/hid/IOHIDManager.h>
#import <IOKit/hid/IOHIDDevice.h>

// Native Ulanzi AU05 Vibe Key HID driver (0xFFF1:0x00DD, vendor usage page 0xFFFC).
// Cross-Mac hardened:
//  - Matches composite USB/USB-C hub interfaces reliably across all macOS versions via PrimaryUsagePage / DeviceUsagePairs.
//  - Runs on CFRunLoopCommonModes so open menus or dialogs never starve HID auth or button events.
//  - Tracks wireless mic link (0x06 0x03 0x0A) so turning on AU05 after plugging in the receiver immediately takes over.
//  - Detects Ulanzi Studio conflict (with vs without legacy .vvdialau05 profile) and supports 1-click quit & takeover.

static const uint32_t kAU05TeaKey[4] = {0xCAA5BACA, 0xBC2A8A6D, 0xCA5A9EBA, 0x9BB88BCA};
static const uint32_t kAU05TeaDelta  = 0x9E3779B9;
static const uint32_t kAU05AuthKeys[16] = {
    0x20141107, 0xC138BF6D, 0xA8AB23C7, 0x73165329,
    0x30629139, 0xD9F4E04C, 0xEC8C35BF, 0x64101856,
    0x47201988, 0x98211053, 0xF0D4ECA9, 0x82991136,
    0x09153583, 0x16141925, 0xBF8A7CED, 0x54557049
};

static IOHIDManagerRef gHidMgr = NULL;
static IOHIDDeviceRef gHidDev = NULL;
static dispatch_queue_t gHidWriteQ = nil;
static uint8_t gHidInBuf[64];
static BOOL gHidAuthed = NO;
static BOOL gHidTakenOver = NO;
static BOOL gHidMicLinked = NO;
static BOOL gHidNoTakeoverFlag = NO;
static BOOL gStudioRunningCached = NO;
static BOOL gStudioHasDialProfile = NO;
static BOOL gForceTakeover = NO;
static uint32_t gHidAuthNonce = 0;
static NSTimer *gHidTickTimer = nil;
static double gHidLastBatteryPoll = 0;
static double gHidLastAuthTry = 0;
static double gHidLastHeartbeat = 0;
static double gHidLastHeartbeatRx = 0;
static double gHidLastLightPoll = 0;
static double gHidLastLinkPoll = 0;
static double gHidLastTakeoverRefresh = 0;
static double gHidLastStandbyCheck = 0;
static BOOL gHidStandbyChecked = NO;
static uint8_t gActiveBtnMask = 0;

// Saved original indicator lights (mode + LED[3] knob halo fields)
static BOOL gLightsLoaded = NO;
static uint8_t gOrigLightMode = 2;
static uint8_t gOrigKnobWorkType = 1;
static uint8_t gOrigKnobWorkTime = 10;
static uint8_t gOrigKnobBreatheLevel = 2;
static uint8_t gOrigKnobBreatheBright = 7;
static uint8_t gOrigKnobSolidBright = 20;
static BOOL gBreathingActive = NO;
static BOOL gBreathingEnabled = YES;

// Callback hooks implemented in Dial.m
static void au05OnInput(Input key);
static void au05OnStateChanged(void);
static void au05Log(NSString *line);

static void au05TeaEncrypt(uint8_t out[64], const uint8_t in[64]) {
    memcpy(out, in, 64);
    for (int off = 0; off < 64; off += 8) {
        uint32_t v0, v1, sum = 0;
        memcpy(&v0, out + off, 4);
        memcpy(&v1, out + off + 4, 4);
        for (int r = 0; r < 32; r++) {
            sum += kAU05TeaDelta;
            v0 += ((v1 << 4) + kAU05TeaKey[0]) ^ (v1 + sum) ^ ((v1 >> 5) + kAU05TeaKey[1]);
            v1 += ((v0 << 4) + kAU05TeaKey[2]) ^ (v0 + sum) ^ ((v0 >> 5) + kAU05TeaKey[3]);
        }
        memcpy(out + off, &v0, 4);
        memcpy(out + off + 4, &v1, 4);
    }
}

static void au05TeaDecrypt(uint8_t out[64], const uint8_t in[64]) {
    memcpy(out, in, 64);
    for (int off = 0; off < 64; off += 8) {
        uint32_t v0, v1, sum = kAU05TeaDelta * 32;
        memcpy(&v0, out + off, 4);
        memcpy(&v1, out + off + 4, 4);
        for (int r = 0; r < 32; r++) {
            v1 -= ((v0 << 4) + kAU05TeaKey[2]) ^ (v0 + sum) ^ ((v0 >> 5) + kAU05TeaKey[3]);
            v0 -= ((v1 << 4) + kAU05TeaKey[0]) ^ (v1 + sum) ^ ((v1 >> 5) + kAU05TeaKey[1]);
            sum -= kAU05TeaDelta;
        }
        memcpy(out + off, &v0, 4);
        memcpy(out + off + 4, &v1, 4);
    }
}

static void au05SendAsync(const uint8_t *payload, size_t len) {
    IOHIDDeviceRef dev = gHidDev;
    if (!dev || !gHidWriteQ) return;
    uint8_t plain[64] = {0}, enc[64] = {0};
    if (len > 64) len = 64;
    memcpy(plain, payload, len);
    au05TeaEncrypt(enc, plain);
    NSData *pkt = [NSData dataWithBytes:enc length:63];
    CFRetain(dev);
    dispatch_async(gHidWriteQ, ^{
        uint8_t report[64] = {0};
        report[0] = 0x55;
        memcpy(report + 1, pkt.bytes, 63);
        if (gHidDev == dev) {
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0x55, report, sizeof(report));
            // 25ms inter-packet pacing on background queue prevents the 2.4GHz dongle from dropping back-to-back writes.
            usleep(25000);
        }
        CFRelease(dev);
    });
}

static void au05SendSync(const uint8_t *payload, size_t len) {
    IOHIDDeviceRef dev = gHidDev;
    if (!dev) return;
    uint8_t plain[64] = {0}, enc[64] = {0}, report[64] = {0};
    if (len > 64) len = 64;
    memcpy(plain, payload, len);
    au05TeaEncrypt(enc, plain);
    report[0] = 0x55;
    memcpy(report + 1, enc, 63);
    IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0x55, report, sizeof(report));
    usleep(25000);
}

static BOOL au05ScanLegacyStudioProfile(void) {
    NSString *profilesDir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Ulanzi/UlanziDeck/ProfilesV2"];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray *items = [fm contentsOfDirectoryAtPath:profilesDir error:nil];
    for (NSString *sub in items) {
        if (![sub hasSuffix:@".ulanziProfile"]) continue;
        NSString *pDir = [[profilesDir stringByAppendingPathComponent:sub] stringByAppendingPathComponent:@"Profiles"];
        for (NSString *page in [fm contentsOfDirectoryAtPath:pDir error:nil]) {
            NSString *mf = [[pDir stringByAppendingPathComponent:page] stringByAppendingPathComponent:@"manifest.json"];
            NSString *txt = [NSString stringWithContentsOfFile:mf encoding:NSUTF8StringEncoding error:nil];
            if (txt && [txt rangeOfString:@"vvdialau05"].location != NSNotFound) return YES;
        }
    }
    return NO;
}

static BOOL au05IsUlanziStudioApp(NSRunningApplication *a) {
    if (!a || a.terminated) return NO;
    NSString *bid = a.bundleIdentifier ?: @"";
    NSString *nm = a.localizedName ?: @"";
    NSString *exe = a.executableURL.lastPathComponent ?: @"";
    return [bid isEqualToString:@"ulanzi.UlanziStudio"] ||
           [bid isEqualToString:@"com.ulanzi.ulanzideck"] ||
           [exe isEqualToString:@"UlanziDeck"] ||
           [nm isEqualToString:@"Ulanzi Studio"];
}

static BOOL au05ScanUlanziStudio(void) {
    for (NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications) {
        if (au05IsUlanziStudioApp(a)) return YES;
    }
    return NO;
}

static BOOL au05UlanziStudioRunning(void) { return gStudioRunningCached; }
static BOOL au05ShouldYieldToStudio(void) { return gStudioRunningCached && !gForceTakeover; }
static BOOL au05StudioBlockingWithoutProfile(void) {
    return gStudioRunningCached && !gForceTakeover && !gStudioHasDialProfile;
}

static void au05QuitUlanziStudio(void) {
    for (NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications) {
        if (au05IsUlanziStudioApp(a)) {
            [a terminate];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                if (!a.terminated) [a forceTerminate];
            });
        }
    }
}

static void au05SendAuth(void) {
    gHidAuthNonce = arc4random();
    if (gHidAuthNonce == 0) gHidAuthNonce = 0x12345678;
    uint8_t p[9] = {0x06, 0x02, 0x05, 0x01, (uint8_t)(gHidAuthNonce & 0x0F)};
    memcpy(p + 5, &gHidAuthNonce, 4);
    au05SendAsync(p, sizeof(p));
    gHidLastAuthTry = NSProcessInfo.processInfo.systemUptime;
}

static void au05SendHeartbeat(void) {
    uint8_t p[] = {0x06, 0x01, 0x23, 0x00, 0x01};
    au05SendAsync(p, sizeof(p));
    gHidLastHeartbeat = NSProcessInfo.processInfo.systemUptime;
}

static void au05QueryMicLink(void) {
    uint8_t p[] = {0x06, 0x03, 0x0A, 0x01};
    au05SendAsync(p, sizeof(p));
    gHidLastLinkPoll = NSProcessInfo.processInfo.systemUptime;
}

static void au05SendTakeover(BOOL take) {
    gHidLastTakeoverRefresh = NSProcessInfo.processInfo.systemUptime;
    BOOL changed = (gHidTakenOver != take);
    gHidTakenOver = take;
    if (gHidDev) {
        uint8_t p[] = {0x01, 0x01, 0x10, 0x00, (uint8_t)(take ? 0x03 : 0x00)};
        uint8_t h[] = {0x01, 0x0B, 0x89, 0x04, (uint8_t)(take ? 0x01 : 0x00)};
        au05SendAsync(p, sizeof(p));
        au05SendAsync(h, sizeof(h));
    }
    if (changed) {
        au05Log([NSString stringWithFormat:@"AU05 takeover=%d", take]);
        au05OnStateChanged();
    }
}

static void au05QueryBattery(void) {
    uint8_t p[] = {0x01, 0x01, 0x02, 0x01};
    au05SendAsync(p, sizeof(p));
    gHidLastBatteryPoll = NSProcessInfo.processInfo.systemUptime;
}

static void au05QueryLights(void) {
    uint8_t p[] = {0x01, 0x0B, 0x88, 0x01};
    au05SendAsync(p, sizeof(p));
    gHidLastLightPoll = NSProcessInfo.processInfo.systemUptime;
}

static void au05QueryStandbyTime(void) {
    uint8_t p[] = {0x01, 0x01, 0x2C, 0x01};
    au05SendAsync(p, sizeof(p));
    gHidLastStandbyCheck = NSProcessInfo.processInfo.systemUptime;
}

static void au05SetStandbyTime(uint32_t seconds) {
    uint8_t p[8] = {0x01, 0x01, 0x2C, 0x02, 0, 0, 0, 0};
    memcpy(p + 4, &seconds, 4);
    au05SendAsync(p, sizeof(p));
}

static uint8_t au05IdleKnobWorkTime(void) {
    // Clamp away legacy 255 ("always on forever") so idle knob LED always turns off after ~10s and saves battery!
    return (gOrigKnobWorkTime >= 1 && gOrigKnobWorkTime <= 60) ? gOrigKnobWorkTime : 10;
}

static void au05SetLightMode(uint8_t mode, BOOL sync) {
    uint8_t p[] = {0x01, 0x0B, 0x88, 0x04, 0x01, 0x00, mode};
    if (sync) au05SendSync(p, sizeof(p)); else au05SendAsync(p, sizeof(p));
}

static void au05SetLedField(uint8_t led, uint8_t field, uint8_t val, BOOL sync) {
    if (led >= 4 || field >= 5) return;
    uint8_t data[64] = {0};
    data[0] = 0x01;
    data[1] = 0x0B;
    data[2] = 0x88;
    data[3] = 0x04;
    data[4] = (uint8_t)(0x04 << field);
    data[5] = led;
    size_t off = 8 + 5 * (size_t)led + (size_t)field;
    if (off < sizeof(data)) data[off] = val;
    if (sync) au05SendSync(data, off + 1); else au05SendAsync(data, off + 1);
}

static void au05ApplyKnobLight(BOOL breathing, BOOL sync) {
    if (!gHidDev) return;
    // mode=2 (per-LED work mode):
    // - During an active call: work_time=255 (continuous breathing halo so call status stays visible).
    // - When idle: restore factory work_time (~10s) so the halo dims/turns off automatically and AU05 sleeps cleanly!
    uint8_t wt = breathing ? 255 : au05IdleKnobWorkTime();
    au05SetLightMode(2, sync);
    au05SetLedField(3, 1, wt, sync);
    if (breathing) {
        au05SetLedField(3, 2, 2, sync);   // breathe speed level 2
        au05SetLedField(3, 3, 20, sync);  // visible breathing brightness
        au05SetLedField(3, 0, 2, sync);   // work_type = breathe
    } else {
        au05SetLedField(3, 4, gOrigKnobSolidBright > 0 ? gOrigKnobSolidBright : 20, sync);
        au05SetLedField(3, 0, 1, sync);   // work_type = solid (auto-off after work_time sec)
    }
}

static void au05ApplyBreathing(BOOL active) {
    if (active && !gBreathingEnabled) active = NO;
    BOOL changed = (active != gBreathingActive);
    gBreathingActive = active;
    if (!gHidDev || !gLightsLoaded || gHidNoTakeoverFlag || au05ShouldYieldToStudio()) return;
    if (!changed) return;
    au05ApplyKnobLight(active, NO);
    au05Log(active ? @"AU05 LED[3] -> breathe (work_time=255, call active)"
                   : [NSString stringWithFormat:@"AU05 LED[3] -> solid (work_time=%d, auto-off idle)", au05IdleKnobWorkTime()]);
}

static void au05SetBreathingEnabled(BOOL enabled) {
    gBreathingEnabled = enabled;
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:@"au05CallBreathing"];
    if (!enabled && gBreathingActive) au05ApplyBreathing(NO);
}

static void au05SetForceTakeover(BOOL force) {
    gForceTakeover = force;
    [NSUserDefaults.standardUserDefaults setBool:force forKey:@"au05ForceTakeover"];
    if (gHidDev && !gHidNoTakeoverFlag) {
        if (!au05ShouldYieldToStudio()) {
            if (gHidAuthed) au05SendTakeover(YES);
            else au05SendAuth();
        } else if (gHidTakenOver) {
            au05SendTakeover(NO);
        }
    }
    au05OnStateChanged();
}

static BOOL au05IsConnected(void) { return gHidDev != NULL; }
static BOOL au05IsStandalone(void) { return gHidDev != NULL && gHidTakenOver; }
static BOOL au05IsMicLinked(void) { return gHidDev != NULL && gHidMicLinked; }

static void au05OnReport(void *ctx, IOReturn res, void *sender, IOHIDReportType type, uint32_t reportID, uint8_t *report, CFIndex len) {
    (void)ctx; (void)res; (void)sender; (void)type; (void)reportID;
    if (len != 64 || report[0] != 0x55) return;
    uint8_t enc[64] = {0}, dec[64] = {0};
    memcpy(enc, report + 1, 63);
    au05TeaDecrypt(dec, enc);

    uint8_t msgType = dec[0] & 0x1F;
    BOOL isReply = (dec[3] & 0x10) != 0;

    // Dongle heartbeat reply (06 01 23)
    if (msgType == 0x06 && (dec[1] & 0x0F) == 0x01 && dec[2] == 0x23) {
        gHidLastHeartbeatRx = NSProcessInfo.processInfo.systemUptime;
        return;
    }

    // Dongle wireless mic active/link reply (06 03 0A)
    if (msgType == 0x06 && isReply && (dec[1] & 0x0F) == 0x03 && dec[2] == 0x0A) {
        gHidLastHeartbeatRx = NSProcessInfo.processInfo.systemUptime;
        BOOL linked = (dec[4] != 0);
        if (linked != gHidMicLinked) {
            gHidMicLinked = linked;
            if (!linked) gActiveBtnMask = 0;
            if (linked) {
                au05QueryBattery();
                if (!gLightsLoaded) au05QueryLights();
                if (!gHidStandbyChecked) au05QueryStandbyTime();
                if (gHidAuthed && !gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
                    au05Log(@"AU05 wireless mic active -> sync takeover & lights");
                    au05SendTakeover(YES);
                    if (gLightsLoaded) au05ApplyKnobLight(gBreathingActive, NO);
                }
            }
            au05OnStateChanged();
        }
        return;
    }

    if (msgType == 0x06 && isReply && (dec[1] & 0x0F) == 0x02 && dec[2] == 0x05) {
        uint8_t idx = dec[4];
        if (idx < 16) {
            uint32_t raw = 0;
            memcpy(&raw, dec + 5, 4);
            uint32_t echoed = raw ^ kAU05AuthKeys[idx];
            if (echoed == gHidAuthNonce) {
                gHidAuthed = YES;
                gHidLastHeartbeatRx = NSProcessInfo.processInfo.systemUptime;
                au05SendHeartbeat();
                au05Log(@"AU05 auth OK");
                if (!gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
                    au05SendTakeover(YES);
                    // Re-affirm takeover 700ms after dongle auth in case wireless mic link was still settling.
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 700 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                        if (gHidDev && gHidAuthed && !gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
                            au05SendTakeover(YES);
                        }
                    });
                }
                au05QueryMicLink();
                if (gHidMicLinked) {
                    au05QueryBattery();
                    au05QueryLights();
                    if (!gHidStandbyChecked) au05QueryStandbyTime();
                }
            }
        }
        return;
    }

    if (msgType == 0x01 && (dec[1] & 0x0F) == 0x01 && dec[2] == 0x02 && (dec[3] & 0x10)) {
        int mv = dec[4] | (dec[5] << 8);
        int pct = dec[6] | (dec[7] << 8);
        if (pct >= 0 && pct <= 100 && mv >= 2000 && mv <= 5000) {
            BOOL changed = (!gHidMicLinked || au05BatteryPct != pct || au05Charging != (dec[10] != 0));
            gHidMicLinked = YES;
            au05BatteryPct = pct;
            au05Charging = (dec[10] != 0);
            if (changed) au05OnStateChanged();
        }
        return;
    }

    if (msgType == 0x0B && dec[1] == 0x7B && dec[5] <= 100) {
        int mv = dec[2] | (dec[3] << 8);
        if (mv >= 2000 && mv <= 5000) {
            BOOL chg = (dec[4] & 0x08) != 0;
            BOOL changed = (!gHidMicLinked || au05BatteryPct != dec[5] || au05Charging != chg);
            gHidMicLinked = YES;
            au05BatteryPct = dec[5];
            au05Charging = chg;
            if (changed) au05OnStateChanged();
        }
        return;
    }

    // Hardware takeover / hooks_mode state echo (81 01 10 10 <val> or 81 0B 89 10 <val>):
    // If another process or firmware reset drops val to 0 while we own AU05, self-heal immediately!
    if (msgType == 0x01 && dec[3] == 0x10 &&
        (((dec[1] & 0x0F) == 0x01 && dec[2] == 0x10) || ((dec[1] & 0x0F) == 0x0B && dec[2] == 0x89))) {
        gHidMicLinked = YES;
        if (dec[4] == 0 && gHidAuthed && !gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
            gHidTakenOver = NO;
            au05Log(@"AU05 takeover/hooks cleared externally -> self-healing takeover & lights");
            au05SendTakeover(YES);
            if (gLightsLoaded) au05ApplyKnobLight(gBreathingActive, NO);
            else au05QueryLights();
        }
        return;
    }

    if (msgType == 0x01 && (dec[1] & 0x0F) == 0x01 && dec[2] == 0x2C && (dec[3] & 0x10)) {
        uint32_t sec = 0;
        memcpy(&sec, dec + 4, 4);
        gHidStandbyChecked = YES;
        if ((sec == 0 || sec < 60) && !gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
            au05Log([NSString stringWithFormat:@"AU05 standby_time=%us -> restoring default 300s (5 min)", sec]);
            au05SetStandbyTime(300);
        }
        return;
    }

    if (msgType == 0x01 && (dec[1] & 0x0F) == 0x0B && dec[2] == 0x88 && dec[3] == 0x11) {
        gHidMicLinked = YES;
        if (!gLightsLoaded) {
            gOrigLightMode = dec[6];
            int o = 8 + 5 * 3;
            gOrigKnobWorkType = dec[o];
            gOrigKnobWorkTime = dec[o + 1];
            gOrigKnobBreatheLevel = dec[o + 2];
            gOrigKnobBreatheBright = dec[o + 3];
            gOrigKnobSolidBright = dec[o + 4] > 0 ? dec[o + 4] : 20;
            gLightsLoaded = YES;
            au05Log([NSString stringWithFormat:@"AU05 lights saved mode=%d knobType=%d wt=%d br=%d/%d",
                     gOrigLightMode, gOrigKnobWorkType, gOrigKnobWorkTime, gOrigKnobBreatheBright, gOrigKnobSolidBright]);
            if (!gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
                au05ApplyKnobLight(gBreathingActive, NO);
            }
        }
        return;
    }

    if (msgType == 0x0B && (dec[1] == 0x0B || dec[1] == 0xF0 || dec[1] == 0x0D)) {
        BOOL woke = (dec[1] == 0xF0) || (dec[1] == 0x0B && (dec[2] & 1) != 0) || (dec[1] == 0x0D && dec[2] == 0);
        if (!woke) {
            gActiveBtnMask = 0;
            if (gHidMicLinked) {
                gHidMicLinked = NO;
                au05Log([NSString stringWithFormat:@"AU05 entered standby/sleep (notice 0x%02x val=%d)", dec[1], dec[2]]);
                au05OnStateChanged();
            }
        }
        if (woke) {
            gHidMicLinked = YES;
            gActiveBtnMask = 0;
            if (gHidAuthed && !gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
                au05Log([NSString stringWithFormat:@"AU05 link/wake notice 0x%02x val=%d -> re-sync takeover & lights", dec[1], dec[2]]);
                au05SendTakeover(YES);
                au05QueryBattery();
                if (!gHidStandbyChecked) au05QueryStandbyTime();
                if (gLightsLoaded) au05ApplyKnobLight(gBreathingActive, NO);
                else au05QueryLights();
            }
            au05OnStateChanged();
        }
        return;
    }

    // Raw key/knob notification: strict rising-edge dedupe for buttons (0..3) and pulse handling for knob (4..5).
    if (msgType == 0x0B && dec[1] == 0x10) {
        gHidLastHeartbeatRx = NSProcessInfo.processInfo.systemUptime;
        gHidMicLinked = YES;
        if (!gHidTakenOver && gHidAuthed && !gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
            au05SendTakeover(YES);
        }
        BOOL allowForward = (gHidTakenOver || (gHidAuthed && !gHidNoTakeoverFlag)) && !au05ShouldYieldToStudio();
        uint8_t status = dec[3], phys = dec[4];
        if (phys < 6 && status <= 1) {
            if (phys >= 4) {
                if (status == 1 && allowForward) {
                    static const Input kRot[2] = {Right, Left};
                    au05OnInput(kRot[phys - 4]);
                }
            } else {
                uint8_t bit = (uint8_t)(1u << phys);
                if (status == 1) {
                    if (!(gActiveBtnMask & bit)) {
                        gActiveBtnMask |= bit;
                        if (allowForward) {
                            static const Input kBtn[4] = {Menu, Confirm, Cross, Push};
                            au05OnInput(kBtn[phys]);
                        }
                    }
                } else {
                    gActiveBtnMask &= (uint8_t)(~bit);
                }
            }
        }
    }
}

static void au05RefreshStudioPresence(void) {
    BOOL up = au05ScanUlanziStudio();
    gStudioHasDialProfile = au05ScanLegacyStudioProfile();
    if (up == gStudioRunningCached) return;
    gStudioRunningCached = up;
    if (gHidDev && !gHidNoTakeoverFlag) {
        if (au05ShouldYieldToStudio() && gHidTakenOver) au05SendTakeover(NO);
        else if (!au05ShouldYieldToStudio()) {
            if (gHidAuthed) au05SendTakeover(YES);
            else au05SendAuth();
        }
    }
    au05OnStateChanged();
}

static void au05Tick(void) {
    if (!gHidDev) return;
    double t = NSProcessInfo.processInfo.systemUptime;
    if (!gHidNoTakeoverFlag) {
        if (!gHidAuthed) {
            if (!au05ShouldYieldToStudio() && t - gHidLastAuthTry >= 1.5) au05SendAuth();
        } else {
            if (!au05ShouldYieldToStudio() && gHidLastHeartbeatRx > 0 && t - gHidLastHeartbeatRx > 6.0) {
                au05Log(@"AU05 heartbeat timeout -> re-auth");
                gHidAuthed = NO;
                gHidTakenOver = NO;
                gActiveBtnMask = 0;
                au05SendAuth();
                return;
            }
            if (t - gHidLastHeartbeat >= 1.0) au05SendHeartbeat();
            if (t - gHidLastLinkPoll >= 5.0) au05QueryMicLink();
            if (au05ShouldYieldToStudio() && gHidTakenOver) {
                au05SendTakeover(NO);
            } else if (!au05ShouldYieldToStudio() && gHidMicLinked) {
                if (!gHidTakenOver) {
                    au05SendTakeover(YES);
                } else if (gBreathingActive && t - gHidLastTakeoverRefresh >= 15.0) {
                    // During an active voice call ONLY, keep wireless takeover alive across >5-min STANDBY_TIME
                    // so mute/hangup work on the 1st press even 20+ minutes into a call.
                    au05SendTakeover(YES);
                }
            }
        }
    }
    // IMPORTANT POWER-SAVING INVARIANT:
    // NEVER poll wireless handset registers (msgType 0x01: battery, lights, standby) on an idle timer!
    // Sending 0x01 packets every 60s resets the AU05 5-minute (300s) standby timer so it can NEVER sleep overnight.
    // Battery updates arrive passively via 0x0B 0x7B notices and once on wake/connect (or during active calls every 5 min).
    if (gHidMicLinked && gBreathingActive && t - gHidLastBatteryPoll >= 300.0) au05QueryBattery();
    if (gHidMicLinked && !gLightsLoaded && t - gHidLastLightPoll >= 5.0) au05QueryLights();
    if (gHidMicLinked && !gHidStandbyChecked && t - gHidLastStandbyCheck >= 5.0) au05QueryStandbyTime();
}

static BOOL au05IsVendorInterface(IOHIDDeviceRef dev) {
    if (!dev) return NO;
    CFTypeRef up = IOHIDDeviceGetProperty(dev, CFSTR(kIOHIDPrimaryUsagePageKey));
    if (up && CFGetTypeID(up) == CFNumberGetTypeID()) {
        int val = 0;
        CFNumberGetValue((CFNumberRef)up, kCFNumberIntType, &val);
        if ((val & 0xFFFF) == 0xFFFC) return YES;
    }
    CFTypeRef pairs = IOHIDDeviceGetProperty(dev, CFSTR(kIOHIDDeviceUsagePairsKey));
    if (pairs && CFGetTypeID(pairs) == CFArrayGetTypeID()) {
        for (NSDictionary *d in (__bridge NSArray *)pairs) {
            if (![d isKindOfClass:NSDictionary.class]) continue;
            NSNumber *p = d[@kIOHIDDeviceUsagePageKey];
            if (p && (p.intValue & 0xFFFF) == 0xFFFC) return YES;
        }
    }
    return NO;
}

static void au05OnMatch(void *ctx, IOReturn res, void *sender, IOHIDDeviceRef dev) {
    (void)ctx; (void)res; (void)sender;
    if (gHidDev || !au05IsVendorInterface(dev)) return;
    gHidDev = dev;
    gHidAuthed = NO;
    gHidTakenOver = NO;
    gHidMicLinked = NO;
    gLightsLoaded = NO;
    gHidStandbyChecked = NO;
    gActiveBtnMask = 0;
    gHidLastHeartbeatRx = 0;
    IOHIDDeviceRegisterInputReportCallback(dev, gHidInBuf, sizeof(gHidInBuf), au05OnReport, NULL);
    au05Log(@"AU05 HID connected (0xFFFC)");
    // Only query dongle-local mic link (0x06 0x03 0x0A) first; never wake a sleeping handset with 0x01 on startup!
    au05QueryMicLink();
    if (!gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) au05SendAuth();
    au05OnStateChanged();
}

static void au05OnRemove(void *ctx, IOReturn res, void *sender, IOHIDDeviceRef dev) {
    (void)ctx; (void)res; (void)sender;
    if (gHidDev != dev) return;
    gHidDev = NULL;
    gHidAuthed = NO;
    gHidTakenOver = NO;
    gHidMicLinked = NO;
    gLightsLoaded = NO;
    gActiveBtnMask = 0;
    gHidLastHeartbeatRx = 0;
    au05BatteryPct = -1;
    au05Charging = NO;
    au05Log(@"AU05 HID disconnected");
    au05OnStateChanged();
}

static void au05StartHID(BOOL noTakeover) {
    gHidNoTakeoverFlag = noTakeover;
    if (!gHidWriteQ) gHidWriteQ = dispatch_queue_create("local.clear.vibevoice.au05hid", DISPATCH_QUEUE_SERIAL);
    gStudioRunningCached = au05ScanUlanziStudio();
    gStudioHasDialProfile = au05ScanLegacyStudioProfile();
    id savedBreath = [NSUserDefaults.standardUserDefaults objectForKey:@"au05CallBreathing"];
    if (savedBreath) gBreathingEnabled = [savedBreath boolValue];
    id savedForce = [NSUserDefaults.standardUserDefaults objectForKey:@"au05ForceTakeover"];
    if (savedForce) gForceTakeover = [savedForce boolValue];
    if (gHidMgr) return;

    NSNotificationCenter *wc = NSWorkspace.sharedWorkspace.notificationCenter;
    [wc addObserverForName:NSWorkspaceDidLaunchApplicationNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * __unused n) {
        au05RefreshStudioPresence();
    }];
    [wc addObserverForName:NSWorkspaceDidTerminateApplicationNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * __unused n) {
        au05RefreshStudioPresence();
    }];
    [wc addObserverForName:NSWorkspaceDidWakeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification * __unused n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 800 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (gHidDev && !gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
                gHidAuthed = NO; gHidTakenOver = NO;
                au05SendAuth();
            }
        });
    }];

    gHidMgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    NSArray *matches = @[
        @{@kIOHIDVendorIDKey: @0xFFF1, @kIOHIDProductIDKey: @0x00DD, @kIOHIDDeviceUsagePageKey: @0xFFFC},
        @{@kIOHIDVendorIDKey: @0xFFF1, @kIOHIDProductIDKey: @0x00DD, @kIOHIDPrimaryUsagePageKey: @0xFFFC}
    ];
    IOHIDManagerSetDeviceMatchingMultiple(gHidMgr, (__bridge CFArrayRef)matches);
    IOHIDManagerRegisterDeviceMatchingCallback(gHidMgr, au05OnMatch, NULL);
    IOHIDManagerRegisterDeviceRemovalCallback(gHidMgr, au05OnRemove, NULL);
    IOHIDManagerScheduleWithRunLoop(gHidMgr, CFRunLoopGetMain(), kCFRunLoopCommonModes);
    IOReturn kr = IOHIDManagerOpen(gHidMgr, kIOHIDOptionsTypeNone);
    au05Log([NSString stringWithFormat:@"AU05 HID manager open kr=0x%x noTakeover=%d studio=%d hasProfile=%d force=%d",
             kr, noTakeover, gStudioRunningCached, gStudioHasDialProfile, gForceTakeover]);
    [gHidTickTimer invalidate];
    gHidTickTimer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * __unused t) {
        au05Tick();
    }];
    [NSRunLoop.mainRunLoop addTimer:gHidTickTimer forMode:NSRunLoopCommonModes];
}

static void au05StopHID(void) {
    [gHidTickTimer invalidate];
    gHidTickTimer = nil;
    if (gHidDev) {
        if (gLightsLoaded && !gHidNoTakeoverFlag && !au05ShouldYieldToStudio()) {
            au05ApplyKnobLight(NO, YES);
            gBreathingActive = NO;
        }
        if (gHidTakenOver) {
            uint8_t p[] = {0x01, 0x01, 0x10, 0x00, 0x00};
            uint8_t h[] = {0x01, 0x0B, 0x89, 0x04, 0x00};
            au05SendSync(p, sizeof(p));
            au05SendSync(h, sizeof(h));
            gHidTakenOver = NO;
        }
    }
    if (gHidMgr) {
        IOHIDManagerClose(gHidMgr, kIOHIDOptionsTypeNone);
        CFRelease(gHidMgr);
        gHidMgr = NULL;
    }
    gHidDev = NULL;
    gHidAuthed = NO;
    gHidTakenOver = NO;
    gHidMicLinked = NO;
}
