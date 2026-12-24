#import <IOKit/hid/IOHIDManager.h>
#import <IOKit/hid/IOHIDDevice.h>

// Native Ulanzi AU05 Vibe Key HID driver (0xFFF1:0x00DD, usage page 0xFFFC).
// Zero main-thread blocking:
//  - All USB HID output writes execute on a dedicated serial background queue.
//  - Ulanzi Studio presence is tracked via NSWorkspace launch/terminate notifications (zero polling).
//  - Hot-plug & macOS sleep/wake automatically re-sync auth, takeover, battery, and lights.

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
static BOOL gHidNoTakeoverFlag = NO;
static BOOL gStudioRunningCached = NO;
static uint32_t gHidAuthNonce = 0;
static NSTimer *gHidTickTimer = nil;
static double gHidLastBatteryPoll = 0;
static double gHidLastAuthTry = 0;
static double gHidLastHeartbeat = 0;
static double gHidLastHeartbeatRx = 0;
static double gHidLastLightPoll = 0;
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

static BOOL au05ScanUlanziStudio(void) {
    for (NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications) {
        if (a.terminated) continue;
        NSString *bid = a.bundleIdentifier ?: @"";
        NSString *nm = a.localizedName ?: @"";
        NSString *exe = a.executableURL.lastPathComponent ?: @"";
        if ([bid isEqualToString:@"com.ulanzi.ulanzideck"] ||
            [exe isEqualToString:@"UlanziDeck"] ||
            [nm isEqualToString:@"Ulanzi Studio"]) {
            return YES;
        }
    }
    return NO;
}

static BOOL au05UlanziStudioRunning(void) {
    return gStudioRunningCached;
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

static void au05SendTakeover(BOOL take) {
    if (!gHidDev) return;
    uint8_t p[] = {0x01, 0x01, 0x10, 0x00, (uint8_t)(take ? 0x03 : 0x00)};
    uint8_t h[] = {0x01, 0x0B, 0x89, 0x04, (uint8_t)(take ? 0x01 : 0x00)};
    au05SendAsync(p, sizeof(p));
    au05SendAsync(h, sizeof(h));
    gHidTakenOver = take;
    au05Log([NSString stringWithFormat:@"AU05 takeover=%d", take]);
    au05OnStateChanged();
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
    // mode=2 (per-LED work mode), work_time=255 (stay lit continuously, never turn off after 10s!)
    au05SetLightMode(2, sync);
    au05SetLedField(3, 1, 255, sync); // work_time = 255 (continuous)
    if (breathing) {
        au05SetLedField(3, 2, 2, sync);   // breathe speed level 2
        au05SetLedField(3, 3, 20, sync);  // visible breathing brightness
        au05SetLedField(3, 0, 2, sync);   // work_type = breathe
    } else {
        au05SetLedField(3, 4, gOrigKnobSolidBright > 0 ? gOrigKnobSolidBright : 20, sync);
        au05SetLedField(3, 0, 1, sync);   // work_type = solid
    }
}

static void au05ApplyBreathing(BOOL active) {
    if (active && !gBreathingEnabled) active = NO;
    BOOL changed = (active != gBreathingActive);
    gBreathingActive = active;
    if (!gHidDev || !gLightsLoaded || gHidNoTakeoverFlag || gStudioRunningCached) return;
    if (!changed) return;
    au05ApplyKnobLight(active, NO);
    au05Log(active ? @"AU05 LED[3] -> breathe (work_time=255, call active)"
                   : @"AU05 LED[3] -> solid (work_time=255, idle)");
}

static void au05SetBreathingEnabled(BOOL enabled) {
    gBreathingEnabled = enabled;
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:@"au05CallBreathing"];
    if (!enabled && gBreathingActive) au05ApplyBreathing(NO);
}

static BOOL au05IsConnected(void) { return gHidDev != NULL; }
static BOOL au05IsStandalone(void) { return gHidDev != NULL && gHidTakenOver; }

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
                if (!gHidNoTakeoverFlag && !gStudioRunningCached) {
                    au05SendTakeover(YES);
                }
                au05QueryBattery();
                au05QueryLights();
            }
        }
        return;
    }

    if (msgType == 0x01 && (dec[1] & 0x0F) == 0x01 && dec[2] == 0x02 && (dec[3] & 0x10)) {
        int mv = dec[4] | (dec[5] << 8);
        int pct = dec[6] | (dec[7] << 8);
        if (pct >= 0 && pct <= 100 && mv >= 2000 && mv <= 5000) {
            BOOL changed = (au05BatteryPct != pct || au05Charging != (dec[10] != 0));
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
            BOOL changed = (au05BatteryPct != dec[5] || au05Charging != chg);
            au05BatteryPct = dec[5];
            au05Charging = chg;
            if (changed) au05OnStateChanged();
        }
        return;
    }

    if (msgType == 0x01 && (dec[1] & 0x0F) == 0x0B && dec[2] == 0x88 && dec[3] == 0x11) {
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
            // Ensure knob halo stays continuously lit (solid when idle, breathing when active) instead of timing out at 10s.
            if (!gHidNoTakeoverFlag && !gStudioRunningCached) {
                au05ApplyKnobLight(gBreathingActive, NO);
            }
        }
        return;
    }

    if (msgType == 0x0B && (dec[1] == 0x0B || dec[1] == 0xF0 || dec[1] == 0x0D)) {
        BOOL woke = (dec[1] == 0xF0) || (dec[1] == 0x0B && (dec[2] & 1) != 0) || (dec[1] == 0x0D && dec[2] == 0);
        if (!woke) {
            gActiveBtnMask = 0;
        }
        if (woke && gHidAuthed && !gHidNoTakeoverFlag && !gStudioRunningCached) {
            gActiveBtnMask = 0;
            au05Log([NSString stringWithFormat:@"AU05 link/wake notice 0x%02x val=%d -> re-sync takeover & lights", dec[1], dec[2]]);
            au05SendTakeover(YES);
            au05QueryBattery();
            if (gLightsLoaded) au05ApplyKnobLight(gBreathingActive, NO);
            else au05QueryLights();
        }
        return;
    }

    // Raw key/knob notification: strict rising-edge dedupe for buttons (0..3) and pulse handling for knob (4..5).
    if (msgType == 0x0B && dec[1] == 0x10) {
        gHidLastHeartbeatRx = NSProcessInfo.processInfo.systemUptime;
        uint8_t status = dec[3], phys = dec[4];
        if (phys < 6 && status <= 1) {
            if (phys >= 4) {
                if (status == 1 && gHidTakenOver && !gStudioRunningCached) {
                    static const Input kRot[2] = {Right, Left};
                    au05OnInput(kRot[phys - 4]);
                }
            } else {
                uint8_t bit = (uint8_t)(1u << phys);
                if (status == 1) {
                    if (!(gActiveBtnMask & bit)) {
                        gActiveBtnMask |= bit;
                        if (gHidTakenOver && !gStudioRunningCached) {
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
    if (up == gStudioRunningCached) return;
    gStudioRunningCached = up;
    if (!gHidDev || gHidNoTakeoverFlag) return;
    if (up && gHidTakenOver) au05SendTakeover(NO);
    else if (!up) {
        if (gHidAuthed) au05SendTakeover(YES);
        else au05SendAuth();
    }
}

static void au05Tick(void) {
    if (!gHidDev) return;
    double t = NSProcessInfo.processInfo.systemUptime;
    if (!gHidNoTakeoverFlag) {
        if (!gHidAuthed) {
            if (!gStudioRunningCached && t - gHidLastAuthTry >= 1.5) au05SendAuth();
        } else {
            // Heartbeat watchdog: if dongle stops replying for >6s, re-auth & re-takeover automatically.
            if (!gStudioRunningCached && gHidLastHeartbeatRx > 0 && t - gHidLastHeartbeatRx > 6.0) {
                au05Log(@"AU05 heartbeat timeout -> re-auth");
                gHidAuthed = NO;
                gHidTakenOver = NO;
                gActiveBtnMask = 0;
                au05SendAuth();
                return;
            }
            if (t - gHidLastHeartbeat >= 1.0) au05SendHeartbeat();
            if (gStudioRunningCached && gHidTakenOver) au05SendTakeover(NO);
            else if (!gStudioRunningCached && !gHidTakenOver) au05SendTakeover(YES);
        }
    }
    if (t - gHidLastBatteryPoll >= 60.0) au05QueryBattery();
    if (!gLightsLoaded && t - gHidLastLightPoll >= 5.0) au05QueryLights();
}

static void au05OnMatch(void *ctx, IOReturn res, void *sender, IOHIDDeviceRef dev) {
    (void)ctx; (void)res; (void)sender;
    if (gHidDev) return;
    gHidDev = dev;
    gHidAuthed = NO;
    gHidTakenOver = NO;
    gLightsLoaded = NO;
    gActiveBtnMask = 0;
    gHidLastHeartbeatRx = 0;
    IOHIDDeviceRegisterInputReportCallback(dev, gHidInBuf, sizeof(gHidInBuf), au05OnReport, NULL);
    au05Log(@"AU05 HID connected");
    au05QueryBattery();
    au05QueryLights();
    if (!gHidNoTakeoverFlag && !gStudioRunningCached) au05SendAuth();
    au05OnStateChanged();
}

static void au05OnRemove(void *ctx, IOReturn res, void *sender, IOHIDDeviceRef dev) {
    (void)ctx; (void)res; (void)sender;
    if (gHidDev != dev) return;
    gHidDev = NULL;
    gHidAuthed = NO;
    gHidTakenOver = NO;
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
    id saved = [NSUserDefaults.standardUserDefaults objectForKey:@"au05CallBreathing"];
    if (saved) gBreathingEnabled = [saved boolValue];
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
            if (gHidDev && !gHidNoTakeoverFlag && !gStudioRunningCached) {
                gHidAuthed = NO; gHidTakenOver = NO;
                au05SendAuth();
            }
        });
    }];

    gHidMgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
    NSDictionary *match = @{
        @kIOHIDVendorIDKey: @0xFFF1,
        @kIOHIDProductIDKey: @0x00DD,
        @kIOHIDDeviceUsagePageKey: @0xFFFC
    };
    IOHIDManagerSetDeviceMatching(gHidMgr, (__bridge CFDictionaryRef)match);
    IOHIDManagerRegisterDeviceMatchingCallback(gHidMgr, au05OnMatch, NULL);
    IOHIDManagerRegisterDeviceRemovalCallback(gHidMgr, au05OnRemove, NULL);
    IOHIDManagerScheduleWithRunLoop(gHidMgr, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    IOReturn kr = IOHIDManagerOpen(gHidMgr, kIOHIDOptionsTypeNone);
    au05Log([NSString stringWithFormat:@"AU05 HID manager open kr=0x%x noTakeover=%d studio=%d", kr, noTakeover, gStudioRunningCached]);
    [gHidTickTimer invalidate];
    gHidTickTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * __unused t) {
        au05Tick();
    }];
}

static void au05StopHID(void) {
    [gHidTickTimer invalidate];
    gHidTickTimer = nil;
    if (gHidDev) {
        if (gLightsLoaded && !gHidNoTakeoverFlag && !gStudioRunningCached) {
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
}
