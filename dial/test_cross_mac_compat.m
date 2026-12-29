#import <Foundation/Foundation.h>
#import <assert.h>
#import <stdio.h>
#import "State.h"

// Synthetic AX harness exercising production CallScan.h & JarvisPanel.h across all 6 assistants & cross-Mac edge cases.
typedef NSMutableDictionary<NSString *, id> FakeNode;
static BOOL readFailed = NO, gFakeTrusted = YES;
static NSString *sourceApp = nil, *deniedApp = nil;
static NSMapTable *snapshotLabels = nil;
static NSArray *names = nil;
static NSMutableDictionary<NSString *, NSArray *> *gFakeProcs = nil;
static NSMapTable *gWinOwner = nil;

static BOOL AXIsProcessTrusted(void) { return gFakeTrusted; }

static id ax(id e, NSString *key) {
    if (!e) return nil;
    if ([key isEqualToString:@"AXWindow"]) return [gWinOwner objectForKey:e];
    FakeNode *n = (FakeNode *)e;
    if ([n[@"_denied"] boolValue]) {
        if (!deniedApp) deniedApp = sourceApp;
        readFailed = YES;
        return nil;
    }
    return n[key];
}

static NSArray *matchingProcesses(NSString *name) {
    return gFakeProcs[name] ?: @[];
}
static id app(NSString *name, BOOL *ambiguous) {
    if (ambiguous) *ambiguous = NO;
    return [matchingProcesses(name) firstObject];
}

static BOOL named(id e, NSString *label) {
    if (!e) return NO;
    return [ax(e, @"AXTitle") isEqual:label] || [ax(e, @"AXDescription") isEqual:label];
}
static void collect(id e, NSString *role, NSMutableArray *out, int depth) {
    if (!e || depth > 72) return;
    NSString *r = ax(e, @"AXRole");
    if ([r isEqual:role]) { [out addObject:e]; return; }
    for (id c in ax(e, @"AXChildren")) collect(c, role, out, depth + 1);
}
static void collectTwo(id e, NSString *r1, NSString *r2, NSMutableArray *o1, NSMutableArray *o2, int depth) {
    if (!e || depth > 72) return;
    NSString *r = ax(e, @"AXRole");
    if ([r isEqual:r1]) { [o1 addObject:e]; return; }
    if ([r isEqual:r2]) { [o2 addObject:e]; return; }
    for (id c in ax(e, @"AXChildren")) collectTwo(c, r1, r2, o1, o2, depth + 1);
}
static NSArray *items(id e, NSString *role) {
    NSMutableArray *a = [NSMutableArray array]; collect(e, role, a, 0); return a;
}
static BOOL has(NSArray *a, NSString *name) { for (id e in a) if (named(e, name)) return YES; return NO; }
static NSArray *buttons(id w) { return items(w, @"AXButton"); }

#import "CallScan.h"

// Stubs needed solely to include JarvisPanel.h's pure helpers (jarvisDot, jarvisControls, jarvisChatCallButton)
static State state;
static NSUUID *requestID;
static Call target;
static NSTimer *watch;
static BOOL ready;
static double began, guardUntil;
static NSDictionary *baseline;
static double now(void) { return 100.0; }
static double wall(void) { return 100.0; }
static NSDictionary *receipt(void) { return nil; }
static void clearSession(void) {}
static void display(NSString * __unused s) {}
typedef const void *AXUIElementRef;
#define kAXPressAction CFSTR("AXPress")
#define kAXErrorSuccess 0
static inline int AXUIElementPerformAction(AXUIElementRef el, CFStringRef act) { (void)el; (void)act; return 0; }
#import "JarvisPanel.h"

static FakeNode *btn(FakeNode *win, NSString *title, NSString *desc, NSString *ident) {
    FakeNode *b = [@{@"AXRole": @"AXButton", @"AXEnabled": @YES} mutableCopy];
    if (title) b[@"AXTitle"] = title;
    if (desc) b[@"AXDescription"] = desc;
    if (ident) b[@"AXIdentifier"] = ident;
    if (win) [gWinOwner setObject:win forKey:b];
    return b;
}
static FakeNode *chk(FakeNode *win, NSString *desc, int val) {
    FakeNode *c = [@{@"AXRole": @"AXCheckBox", @"AXEnabled": @YES, @"AXDescription": desc, @"AXValue": @(val)} mutableCopy];
    if (win) [gWinOwner setObject:win forKey:c];
    return c;
}
static FakeNode *winWith(NSString *title, BOOL isMain, NSArray *children) {
    FakeNode *w = [@{@"AXRole": @"AXWindow", @"AXTitle": title ?: @"", @"AXMain": @(isMain), @"AXChildren": children ?: @[]} mutableCopy];
    for (FakeNode *c in children) [gWinOwner setObject:w forKey:c];
    return w;
}

int main(void) { @autoreleasepool {
    names = @[@"Codex", @"Jarvis", @"Skydive", @"Grok Bot", @"Muse", @"Antigravity"];
    gFakeProcs = [NSMutableDictionary dictionary];
    gWinOwner = [NSMapTable strongToWeakObjectsMapTable];

    // 1. ChatGPT window titled "ChatGPT" (v26+ bug fix: no longer requires title == "Codex")
    FakeNode *wChat = winWith(@"ChatGPT", YES, @[]);
    FakeNode *bStartCn = btn(wChat, @"开始新的语音聊天", nil, nil);
    wChat[@"AXChildren"] = @[bStartCn];
    gFakeProcs[@"ChatGPT"] = @[@{@"AXWindows": @[wChat]}];
    assert(probe() == Idle && startControl == bStartCn && codexInAgentTabOnly == NO);

    // 2. ChatGPT window with modern English "Use voice mode" / "Start voice"
    FakeNode *wChatEn = winWith(@"ChatGPT — Project", YES, @[]);
    FakeNode *bStartEn = btn(wChatEn, nil, @"Use voice mode", nil);
    wChatEn[@"AXChildren"] = @[bStartEn];
    gFakeProcs[@"ChatGPT"] = @[@{@"AXWindows": @[wChatEn]}];
    assert(probe() == Idle && startControl == bStartEn);

    // 3. ChatGPT open in Codex coding agent tab only (no voice button, only Dictate/Send)
    FakeNode *wAgent = winWith(@"ChatGPT", YES, @[]);
    wAgent[@"AXChildren"] = @[btn(wAgent, @"听写", nil, nil), btn(wAgent, @"发送", nil, nil)];
    gFakeProcs[@"ChatGPT"] = @[@{@"AXWindows": @[wAgent]}];
    assert(probe() == Idle && startControl == nil && codexInAgentTabOnly == YES);
    [gFakeProcs removeAllObjects];

    // 4. TWO Antigravity workspace windows open simultaneously -> picks AXMain=YES window instead of failing!
    FakeNode *wAg1 = winWith(@"Workspace A", NO, @[]);
    FakeNode *bAg1 = btn(wAg1, nil, @"Start Voice mode", nil);
    wAg1[@"AXChildren"] = @[bAg1];
    FakeNode *wAg2 = winWith(@"Workspace B", YES, @[]);
    FakeNode *bAg2 = btn(wAg2, nil, @"Start Voice mode", nil);
    wAg2[@"AXChildren"] = @[bAg2];
    gFakeProcs[@"Antigravity"] = @[@{@"AXWindows": @[wAg1, wAg2]}];
    assert(probe() == Idle && agStartControl == bAg2 && agStartWindow == wAg2);

    // 5. Deep Electron DOM (depth = 60 > old 48 limit) -> neither poisons readFailed nor misses button!
    FakeNode *wDeep = winWith(@"Antigravity Deep Chat", YES, @[]);
    FakeNode *bDeep = btn(wDeep, nil, @"Start Voice mode", nil);
    id cur = bDeep;
    for (int d = 0; d < 58; d++) {
        cur = [@{@"AXRole": @"AXGroup", @"AXChildren": @[cur]} mutableCopy];
    }
    wDeep[@"AXChildren"] = @[cur];
    gFakeProcs[@"Antigravity"] = @[@{@"AXWindows": @[wDeep]}];
    assert(probe() == Idle && agStartControl == bDeep && readFailed == NO);

    // 6. Non-standard popover/tooltip window alongside real window -> skipped cleanly (never returns Unknown!)
    FakeNode *badPopover = [@{@"AXRole": @"AXPopover"} mutableCopy];
    FakeNode *emptyWin = [@{@"AXRole": @"AXWindow"} mutableCopy];
    gFakeProcs[@"Antigravity"] = @[@{@"AXWindows": @[badPopover, emptyWin, wAg2]}];
    assert(probe() == Idle && agStartControl == bAg2);
    [gFakeProcs removeAllObjects];

    // 7. Jarvis Dot menu bar item with unread badge ("Dot, 3 unread messages" & "Dot，5 条未读消息")
    FakeNode *dotUnreadEn = [@{@"AXRole": @"AXMenuBarItem", @"AXEnabled": @YES, @"AXDescription": @"Dot, 3 unread messages"} mutableCopy];
    FakeNode *spotEn = [@{@"AXExtrasMenuBar": @{@"AXRole": @"AXMenuBar", @"AXChildren": @[dotUnreadEn]}} mutableCopy];
    assert(jarvisDot(spotEn) == dotUnreadEn);

    FakeNode *dotUnreadCn = [@{@"AXRole": @"AXMenuBarItem", @"AXEnabled": @YES, @"AXDescription": @"Dot，5 条未读消息"} mutableCopy];
    FakeNode *spotCn = [@{@"AXExtrasMenuBar": @{@"AXRole": @"AXMenuBar", @"AXChildren": @[dotUnreadCn]}} mutableCopy];
    assert(jarvisDot(spotCn) == dotUnreadCn);

    // 8. Grok Bot active call detection
    FakeNode *wGrok = winWith(@"Grok Bot", YES, @[]);
    FakeNode *bGrokEnd = btn(wGrok, @"挂断", nil, nil);
    FakeNode *bGrokMic = btn(wGrok, nil, @"Mute mic", nil);
    wGrok[@"AXChildren"] = @[bGrokEnd, bGrokMic];
    gFakeProcs[@"Grok"] = @[@{@"AXWindows": @[wGrok]}];
    assert(probe() == Grok && liveStop == bGrokEnd && liveMic == bGrokMic && micState(liveMic) == 0);
    [gFakeProcs removeAllObjects];

    // 9. Muse active PiP call + hatch-full main window mirror ignored cleanly
    FakeNode *wMuseMain = winWith(@"Muse", NO, @[]);
    wMuseMain[@"AXIdentifier"] = @"hatch-full";
    wMuseMain[@"AXChildren"] = @[btn(wMuseMain, @"结束语音通话", nil, nil)];
    FakeNode *wMusePip = winWith(@"Muse Call", YES, @[]);
    wMusePip[@"AXIdentifier"] = @"VoiceCallPictureInPicture";
    FakeNode *bMuseEnd = btn(wMusePip, @"结束通话", nil, @"voice-call-end-control");
    FakeNode *bMuseMic = btn(wMusePip, @"静音", nil, @"voice-call-microphone-control");
    wMusePip[@"AXChildren"] = @[bMuseEnd, bMuseMic];
    gFakeProcs[@"Muse"] = @[@{@"AXWindows": @[wMuseMain, wMusePip]}];
    assert(probe() == Muse && liveStop == bMuseEnd && liveMic == bMuseMic);
    [gFakeProcs removeAllObjects];

    // 10. Skydive active call detection
    FakeNode *wSky = winWith(@"Skydive Launcher", YES, @[]);
    FakeNode *bSkyStop = btn(wSky, @"Stop Skydive", nil, nil);
    wSky[@"AXChildren"] = @[bSkyStop];
    FakeNode *mSkyStop = [@{@"AXRole": @"AXMenuItem", @"AXTitle": @"Stop Voice", @"AXEnabled": @YES} mutableCopy];
    gFakeProcs[@"Skydive"] = @[@{@"AXWindows": @[wSky], @"AXMenuBar": @{@"AXRole": @"AXMenuBar", @"AXChildren": @[mSkyStop]}}];
    assert(probe() == Skydive && skyButton == bSkyStop);
    [gFakeProcs removeAllObjects];

    // 11. Antigravity active call with muted AXCheckBox toggle
    FakeNode *wAgCall = winWith(@"Antigravity", YES, @[]);
    FakeNode *bAgEnd = btn(wAgCall, nil, @"End Voice mode", nil);
    FakeNode *cAgMic = chk(wAgCall, @"Unmute mic", 1);
    wAgCall[@"AXChildren"] = @[bAgEnd, cAgMic];
    gFakeProcs[@"Antigravity"] = @[@{@"AXWindows": @[wAgCall]}];
    assert(probe() == Antigravity && liveStop == bAgEnd && liveMic == cAgMic && micState(liveMic) == 1);

    // 12. Genuine two-app active call conflict (Antigravity + Grok both in call) -> returns Unknown
    gFakeProcs[@"Grok"] = @[@{@"AXWindows": @[wGrok]}];
    assert(probe() == Unknown);
    [gFakeProcs removeAllObjects];

    // 13. Chinese Antigravity UI ("启动语音模式" / "结束语音模式" / "将麦克风静音")
    FakeNode *wAgCnIdle = winWith(@"ESP32 语音控制小车", YES, @[]);
    FakeNode *bAgCnStart = btn(wAgCnIdle, nil, @"启动语音模式", nil);
    wAgCnIdle[@"AXChildren"] = @[bAgCnStart];
    gFakeProcs[@"Antigravity"] = @[@{@"AXWindows": @[wAgCnIdle]}];
    assert(probe() == Idle && agStartControl == bAgCnStart);

    FakeNode *wAgCnCall = winWith(@"ESP32 语音控制小车", YES, @[]);
    FakeNode *bAgCnEnd = btn(wAgCnCall, nil, @"结束语音模式", nil);
    FakeNode *cAgCnMic = chk(wAgCnCall, @"将麦克风静音", 0);
    wAgCnCall[@"AXChildren"] = @[bAgCnEnd, cAgCnMic];
    gFakeProcs[@"Antigravity"] = @[@{@"AXWindows": @[wAgCnCall]}];
    assert(probe() == Antigravity && liveStop == bAgCnEnd && liveMic == cAgCnMic && micState(liveMic) == 0);
    [gFakeProcs removeAllObjects];

    // 14. Chinese ChatGPT UI ("开启语音聊天") even if sidebar has a chat named "开始语音"
    FakeNode *wGptCn = winWith(@"ChatGPT", YES, @[]);
    FakeNode *bGptSidebar = btn(wGptCn, @"开始语音", @"开始语音", nil);
    FakeNode *bGptCnStart = btn(wGptCn, @"开启语音聊天", @"开启语音聊天", nil);
    wGptCn[@"AXChildren"] = @[bGptSidebar, bGptCnStart];
    gFakeProcs[@"ChatGPT"] = @[@{@"AXWindows": @[wGptCn]}];
    assert(probe() == Idle && startControl == bGptCnStart && codexInAgentTabOnly == NO);
    [gFakeProcs removeAllObjects];

    // 15. Chinese ChatGPT active voice call ("停止语音聊天" + "将麦克风静音" / "取消麦克风静音")
    FakeNode *wGptCall = winWith(@"ChatGPT", YES, @[]);
    FakeNode *bGptStop = btn(wGptCall, @"停止语音聊天", @"停止语音聊天", nil);
    FakeNode *bGptMute = btn(wGptCall, @"将麦克风静音", @"将麦克风静音", nil);
    wGptCall[@"AXChildren"] = @[bGptStop, bGptMute];
    gFakeProcs[@"ChatGPT"] = @[@{@"AXWindows": @[wGptCall]}];
    assert(probe() == Codex && liveStop == bGptStop && liveMic == bGptMute && micState(liveMic) == 0);
    bGptMute[@"AXTitle"] = @"取消麦克风静音";
    bGptMute[@"AXDescription"] = @"取消麦克风静音";
    assert(probe() == Codex && liveMic == bGptMute && micState(liveMic) == 1);

    printf("CROSS_MAC_6APP_TESTS_PASSED (15/15)\n");
    return 0;
}}
