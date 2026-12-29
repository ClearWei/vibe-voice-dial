#import <Carbon/Carbon.h>

// Native Zero-Friction Cross-Mac Setup & Compatibility Wizard + Optional Global Hotkey (Ctrl+Option+Space).
// Runs a 1s refresh timer ONLY while the wizard window is visible -> 0.0% idle CPU.

static NSWindow *gWizardWin = nil;
static NSTextField *gWizHidLabel = nil;
static NSButton *gWizQuitStudioBtn = nil;
static NSTextField *gWizAxLabel = nil;
static NSTextField *gWizAppsLabel = nil;
static NSButton *gWizHotkeyChk = nil;
static NSButton *gWizLoginChk = nil;
static NSTimer *gWizTimer = nil;
static EventHotKeyRef gHotKeyRef = NULL;
static EventHandlerRef gHotKeyHandlerRef = NULL;
static BOOL gHotKeyEnabled = YES;

static void handle(Input key);
static BOOL loginItemEnabled(void);
static void setLoginItemEnabled(BOOL enable);
static void updateStatusMenu(void);

static OSStatus onGlobalHotKey(EventHandlerCallRef __unused next, EventRef __unused event, void * __unused userData) {
    if (!AXIsProcessTrusted() && state.visible) {
        state.visible = NO;
        [dismiss invalidate];
        stopDialAnimation();
        [panel orderOut:nil];
    }
    handle(Push);
    return noErr;
}

static void applyGlobalHotKey(BOOL enable) {
    gHotKeyEnabled = enable;
    [NSUserDefaults.standardUserDefaults setBool:enable forKey:@"vvdGlobalHotKey"];
    if (!gHotKeyHandlerRef) {
        EventTypeSpec spec = { kEventClassKeyboard, kEventHotKeyPressed };
        InstallApplicationEventHandler(&onGlobalHotKey, 1, &spec, NULL, &gHotKeyHandlerRef);
    }
    if (gHotKeyRef) {
        UnregisterEventHotKey(gHotKeyRef);
        gHotKeyRef = NULL;
    }
    if (enable) {
        EventHotKeyID hkID = { 'VVDD', 1 };
        RegisterEventHotKey(kVK_Space, controlKey | optionKey, hkID, GetApplicationEventTarget(), 0, &gHotKeyRef);
    }
}

static void initGlobalHotKeyFromDefaults(void) {
    id saved = [NSUserDefaults.standardUserDefaults objectForKey:@"vvdGlobalHotKey"];
    BOOL en = saved ? [saved boolValue] : YES;
    applyGlobalHotKey(en);
}

static void promptAccessibilitySystemSettings(void) {
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES});
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
    NSString *bundlePath = NSBundle.mainBundle.bundlePath;
    if (bundlePath.length) {
        [NSWorkspace.sharedWorkspace selectFile:bundlePath inFileViewerRootedAtPath:@""];
    }
}

static void resetAndPromptAccessibilityTCC(void) {
    NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"local.clear.VibeVoice.dial.Dial";
    NSTask *t = [NSTask new];
    t.executableURL = [NSURL fileURLWithPath:@"/usr/bin/tccutil"];
    t.arguments = @[@"reset", @"Accessibility", bid];
    [t launchAndReturnError:nil];
    [t waitUntilExit];
    logEvent([NSString stringWithFormat:@"TCC reset Accessibility for %@ exit=%d", bid, t.terminationStatus]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        promptAccessibilitySystemSettings();
    });
}

static void refreshSetupWizard(void) {
    if (!gWizardWin) return;

    // 1. AU05 Hardware Status
    if (au05StudioBlockingWithoutProfile()) {
        gWizHidLabel.stringValue = @"⚠️ 检测到 Ulanzi Studio 正在后台占用 AU05（本机无圆盘配置，按键会无反应）";
        gWizHidLabel.textColor = [NSColor systemOrangeColor];
        gWizQuitStudioBtn.hidden = NO;
    } else if (au05IsStandalone()) {
        NSString *bat = au05BatteryPct >= 0
            ? [NSString stringWithFormat:@" · 电量 %d%%%@", au05BatteryPct, au05Charging ? @" (充电中)" : @""]
            : (au05IsMicLinked() ? @" · 已无线连接" : @" · 接收器已就绪（请确认 AU05 侧边电源已开）");
        gWizHidLabel.stringValue = [NSString stringWithFormat:@"✅ AU05 已独立直连接管%@", bat];
        gWizHidLabel.textColor = [NSColor systemGreenColor];
        gWizQuitStudioBtn.hidden = YES;
    } else if (au05IsConnected() && au05UlanziStudioRunning()) {
        gWizHidLabel.stringValue = @"ℹ️ 兼容 Ulanzi Studio 模式运行中（也可点击右侧切换为独立直连）";
        gWizHidLabel.textColor = [NSColor secondaryLabelColor];
        gWizQuitStudioBtn.hidden = NO;
    } else {
        gWizHidLabel.stringValue = @"⚪️ 未检测到 AU05 USB 接收器（插上即自动接管；无硬件可用 ⌃⌥Space 测试圆盘）";
        gWizHidLabel.textColor = [NSColor secondaryLabelColor];
        gWizQuitStudioBtn.hidden = YES;
    }

    // 2. Accessibility Permission Status
    BOOL trusted = AXIsProcessTrusted();
    if (trusted) {
        gWizAxLabel.stringValue = @"✅ 辅助功能权限已生效（无需重启，可直接语音呼叫与挂断）";
        gWizAxLabel.textColor = [NSColor systemGreenColor];
    } else {
        gWizAxLabel.stringValue = @"❌ 未获得辅助功能权限（若设置里开关已是蓝色仍显示未授权，请点「修复开关失效」）";
        gWizAxLabel.textColor = [NSColor systemRedColor];
    }

    // 3. Installed Voice Assistants Matrix
    NSArray *keys = @[@"ChatGPT", @"Jarvis", @"Skydive", @"Grok", @"Muse", @"Antigravity"];
    NSArray *titles = @[@"Codex / ChatGPT", @"Jarvis (Dot)", @"Skydive", @"Grok Bot", @"Muse", @"Antigravity"];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSUInteger i = 0; i < keys.count; i++) {
        NSString *k = keys[i];
        BOOL running = matchingProcesses(k).count > 0;
        NSURL *url = resolveAppURL(k);
        BOOL installed = (url != nil);
        if (!installed && [k isEqualToString:@"Skydive"]) {
            installed = ([NSWorkspace.sharedWorkspace URLForApplicationToOpenURL:[NSURL URLWithString:@"codex://skydive"]] != nil);
        }
        NSString *st = running ? @"🟢 已运行" : (installed ? @"🔵 已安装" : @"⚪️ 未安装");
        [lines addObject:[NSString stringWithFormat:@"%@: %@", titles[i], st]];
    }
    gWizAppsLabel.stringValue = [NSString stringWithFormat:@"%@    |    %@\n%@    |    %@\n%@    |    %@",
                                 lines[0], lines[1], lines[2], lines[3], lines[4], lines[5]];

    gWizHotkeyChk.state = gHotKeyEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    gWizLoginChk.state = loginItemEnabled() ? NSControlStateValueOn : NSControlStateValueOff;
    updateStatusMenu();
}

@interface WizardController : NSObject <NSWindowDelegate>
@end
@implementation WizardController
- (void)windowWillClose:(NSNotification *)__unused notification {
    [gWizTimer invalidate];
    gWizTimer = nil;
}
- (void)onQuitStudio:(id)__unused sender {
    au05QuitUlanziStudio();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        au05RefreshStudioPresence();
        refreshSetupWizard();
    });
}
- (void)onOpenAx:(id)__unused sender {
    promptAccessibilitySystemSettings();
}
- (void)onResetAx:(id)__unused sender {
    resetAndPromptAccessibilityTCC();
}
- (void)onPreviewDial:(id)__unused sender {
    state.visible = YES;
    display(nil);
}
- (void)onToggleHotkey:(NSButton *)sender {
    applyGlobalHotKey(sender.state == NSControlStateValueOn);
    updateStatusMenu();
}
- (void)onToggleLogin:(NSButton *)sender {
    setLoginItemEnabled(sender.state == NSControlStateValueOn);
    updateStatusMenu();
}
@end

static WizardController *gWizCtrl = nil;

static NSTextField *wizLabel(NSRect frame, NSString *text, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSTextField *tf = [[NSTextField alloc] initWithFrame:frame];
    tf.stringValue = text;
    tf.bezeled = NO;
    tf.drawsBackground = NO;
    tf.editable = NO;
    tf.selectable = NO;
    tf.lineBreakMode = NSLineBreakByWordWrapping;
    tf.usesSingleLineMode = NO;
    tf.font = [NSFont systemFontOfSize:size weight:weight];
    if (color) tf.textColor = color;
    return tf;
}

static NSButton *wizButton(NSRect frame, NSString *title, SEL action) {
    NSButton *b = [[NSButton alloc] initWithFrame:frame];
    b.title = title;
    b.bezelStyle = NSBezelStyleRounded;
    b.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
    b.target = gWizCtrl;
    b.action = action;
    return b;
}

static void showSetupWizard(void) {
    if (!gWizCtrl) gWizCtrl = [WizardController new];
    if (!gWizardWin) {
        NSRect frame = NSMakeRect(0, 0, 560, 420);
        gWizardWin = [[NSWindow alloc] initWithContentRect:frame
                                                 styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
        gWizardWin.title = @"VibeVoice Dial v12.2 · 跨机环境与权限向导";
        gWizardWin.releasedWhenClosed = NO;
        gWizardWin.level = NSFloatingWindowLevel;
        gWizardWin.delegate = gWizCtrl;

        NSView *cv = gWizardWin.contentView;
        [cv addSubview:wizLabel(NSMakeRect(24, 372, 512, 26), @"VibeVoice Dial 环境与兼容性自检", 17, NSFontWeightBold, NSColor.labelColor)];
        [cv addSubview:wizLabel(NSMakeRect(24, 350, 512, 20), @"换新电脑只需核对下方前两项变绿即可使用，授权后自动识别无需重启。", 12, NSFontWeightRegular, NSColor.secondaryLabelColor)];

        // Section 1: AU05 Hardware
        [cv addSubview:wizLabel(NSMakeRect(24, 314, 240, 20), @"1. Ulanzi AU05 硬件连接", 13.5, NSFontWeightSemibold, NSColor.labelColor)];
        gWizQuitStudioBtn = wizButton(NSMakeRect(360, 310, 176, 28), @"退出 Ulanzi Studio 并接管", @selector(onQuitStudio:));
        [cv addSubview:gWizQuitStudioBtn];
        gWizHidLabel = wizLabel(NSMakeRect(24, 276, 512, 34), @"检测中…", 12.5, NSFontWeightMedium, NSColor.secondaryLabelColor);
        [cv addSubview:gWizHidLabel];

        // Section 2: Accessibility TCC
        [cv addSubview:wizLabel(NSMakeRect(24, 240, 260, 20), @"2. macOS 辅助功能权限（控制语音必需）", 13.5, NSFontWeightSemibold, NSColor.labelColor)];
        gWizAxLabel = wizLabel(NSMakeRect(24, 200, 512, 36), @"检测中…", 12.5, NSFontWeightMedium, NSColor.secondaryLabelColor);
        [cv addSubview:gWizAxLabel];
        [cv addSubview:wizButton(NSMakeRect(24, 166, 172, 30), @"打开辅助功能并定位应用", @selector(onOpenAx:))];
        [cv addSubview:wizButton(NSMakeRect(204, 166, 214, 30), @"修复开关失效（一键重置旧签名）", @selector(onResetAx:))];

        // Section 3: 6 Voice Assistants
        [cv addSubview:wizLabel(NSMakeRect(24, 128, 340, 20), @"3. 本机语音助手兼容性检测", 13.5, NSFontWeightSemibold, NSColor.labelColor)];
        gWizAppsLabel = wizLabel(NSMakeRect(24, 66, 512, 58), @"检测中…", 12, NSFontWeightRegular, NSColor.labelColor);
        [cv addSubview:gWizAppsLabel];

        // Bottom controls
        gWizHotkeyChk = [NSButton checkboxWithTitle:@"启用键盘快捷键 ⌃⌥Space 呼出圆盘" target:gWizCtrl action:@selector(onToggleHotkey:)];
        gWizHotkeyChk.frame = NSMakeRect(24, 22, 236, 24);
        [cv addSubview:gWizHotkeyChk];

        gWizLoginChk = [NSButton checkboxWithTitle:@"登录时自动启动" target:gWizCtrl action:@selector(onToggleLogin:)];
        gWizLoginChk.frame = NSMakeRect(266, 22, 130, 24);
        [cv addSubview:gWizLoginChk];

        [cv addSubview:wizButton(NSMakeRect(408, 18, 128, 30), @"弹出 3D 圆盘测试", @selector(onPreviewDial:))];
    }

    refreshSetupWizard();
    [gWizardWin center];
    [gWizardWin makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];

    [gWizTimer invalidate];
    gWizTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * __unused t) {
        if (!gWizardWin.visible) {
            [gWizTimer invalidate];
            gWizTimer = nil;
            return;
        }
        refreshSetupWizard();
    }];
}
