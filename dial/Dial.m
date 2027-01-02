#import <AudioToolbox/AudioToolbox.h>
#import <Cocoa/Cocoa.h>
#import <CoreAudio/CoreAudio.h>
#import "State.h"
#import "AX.h"
#import "Panel.h"

static NSString *base(void){return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/VibeVoice/Dial"];}
#import "CallScan.h"
#import "AU05HID.h"
static NSTimer *breathWatchTimer=nil;
static BOOL fastVerifyCachedCall(void);
static BOOL focusAndReturnElectron(id button);
static BOOL focusAndSpaceElectron(id button);
static BOOL clickElectronButton(id proc,id button);
static void cacheLiveCall(Call c);
static void watchMuseAutoConfirm(void);
static void activateSkydiveVoice(void);
static void logEvent(NSString *line);
static void stopBreathWatch(void){[breathWatchTimer invalidate];breathWatchTimer=nil;}
static void startBreathWatch(void){
    if(breathWatchTimer)return;
    breathWatchTimer=[NSTimer scheduledTimerWithTimeInterval:2.5 repeats:YES block:^(NSTimer * __unused t){
        if(!fastVerifyCachedCall()){/* clearCachedCall() stops timer & restores LED */}
    }];
}
static NSDictionary *loadUserConfig(void){
    NSString *p=[NSHomeDirectory() stringByAppendingPathComponent:@".config/vibe-voice-dial/config.json"];
    NSData *d=[NSData dataWithContentsOfFile:p];
    if(!d)return @{};
    id obj=[NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    return [obj isKindOfClass:NSDictionary.class]?obj:@{};
}
static id jarvisChat(void);
static id jarvisChatCallButton(id window);
static id jarvisDot(id spot);
static NSArray *jarvisControls(id window);
static BOOL hasAXPressAction(id btn){
    if(!btn)return NO;
    CFArrayRef acts=NULL;
    if(AXUIElementCopyActionNames((__bridge AXUIElementRef)btn,&acts)!=kAXErrorSuccess||!acts)return NO;
    NSArray *list=CFBridgingRelease(acts);
    return [list containsObject:(__bridge NSString *)kAXPressAction];
}
static BOOL pressStartButtonNative(id btn){
    if(!btn||![ax(btn,@"AXEnabled") isEqual:@YES])return NO;
    // Chromium/Aperitif apps (e.g. ChatGPT/Codex) omit AXPress from AXActions yet return kAXErrorSuccess as a silent no-op!
    if(hasAXPressAction(btn)&&AXUIElementPerformAction((__bridge AXUIElementRef)btn,kAXPressAction)==kAXErrorSuccess)return YES;
    return focusAndReturnElectron(btn)||focusAndSpaceElectron(btn);
}
static BOOL startGrokNative(void){
    NSURL *u=resolveAppURL(@"Grok");
    if(!u){display(@"本机未安装 Grok Bot");return NO;}
    [NSWorkspace.sharedWorkspace openURL:u];
    display(@"Grok Bot · 正在发起语音…");
    __block int tries=0;
    __block BOOL openedMenu=NO;
    NSTimer *t=[NSTimer scheduledTimerWithTimeInterval:0.35 repeats:YES block:^(NSTimer *timer){
        if(++tries>28){
            [timer invalidate];
            display(@"Grok Bot · 未找到发起语音键，请打开主聊天");
            return;
        }
        BOOL amb=NO;readFailed=NO;
        id proc=app(@"Grok",&amb);
        if(amb||!proc)return;
        NSArray *wins=ax(proc,@"AXWindows");
        if((!wins||!wins.count)&&!openedMenu){
            id extra=ax(proc,@"AXExtrasMenuBar");
            for(id item in items(extra,@"AXMenuBarItem")){
                AXUIElementPerformAction((__bridge AXUIElementRef)item,kAXPressAction);
                usleep(120000);
                id openItem=unique(items(item,@"AXMenuItem"),@[@"打开 Grok Bot",@"Open Grok Bot"]);
                if(openItem){
                    openedMenu=YES;
                    AXUIElementPerformAction((__bridge AXUIElementRef)openItem,kAXPressAction);
                    break;
                }
            }
            return;
        }
        for(id w in wins){
            NSArray *b=buttons(w);
            if(has(b,@"挂断")||has(b,@"Hang up")){
                [timer invalidate];
                Call live=probe();if(live>=Codex)cacheLiveCall(live);
                display(@"Grok Bot · 已在通话中");
                return;
            }
            id startBtn=unique(b,@[@"发起语音聊天",@"Start voice chat",@"Start Voice",@"开启语音"]);
            if(startBtn&&[ax(startBtn,@"AXEnabled") isEqual:@YES]){
                [timer invalidate];
                BOOL ok=pressStartButtonNative(startBtn);
                display(ok?@"Grok Bot · 已发起语音":@"Grok Bot · 语音键未响应");
                if(ok){
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,700*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                        Call live=probe();if(live>=Codex)cacheLiveCall(live);
                    });
                }
                return;
            }
        }
    }];
    (void)t;
    return YES;
}
static BOOL startMuseNative(void){
    NSURL *u=resolveAppURL(@"Muse");
    if(!u){display(@"本机未安装 Muse");return NO;}
    watchMuseAutoConfirm();
    [NSWorkspace.sharedWorkspace openURL:u];
    display(@"Muse · 正在发起语音…");
    __block int tries=0;
    NSTimer *t=[NSTimer scheduledTimerWithTimeInterval:0.35 repeats:YES block:^(NSTimer *timer){
        if(++tries>28){[timer invalidate];display(@"Muse · 未找到呼叫助手按钮，请查看主窗口");return;}
        BOOL amb=NO;readFailed=NO;
        id proc=app(@"Muse",&amb);
        if(amb||!proc)return;
        for(id w in ax(proc,@"AXWindows")){
            NSArray *b=buttons(w);
            if(has(b,@"发起通话")||has(b,@"挂断"))return;
            id callBtn=unique(b,@[@"呼叫助手",@"Call assistant"]);
            if(callBtn&&[ax(callBtn,@"AXEnabled") isEqual:@YES]){
                [timer invalidate];
                BOOL ok=pressStartButtonNative(callBtn);
                display(ok?@"Muse · 已请求呼叫，等待确认":@"Muse · 呼叫键未响应");
                return;
            }
        }
    }];
    (void)t;
    return YES;
}
static BOOL startSkydiveNative(void){
    NSURL *u=resolveAppURL(@"Skydive");
    NSURL *scheme=[NSURL URLWithString:@"codex://skydive"];
    if(u){
        [NSWorkspace.sharedWorkspace openURL:u];
    }else if([NSWorkspace.sharedWorkspace URLForApplicationToOpenURL:scheme]){
        [NSWorkspace.sharedWorkspace openURL:scheme];
    }else{
        display(@"本机未安装 Skydive");
        return NO;
    }
    display(@"Skydive · 正在开启语音…");
    activateSkydiveVoice();
    return YES;
}
static BOOL startJarvisNative(void){
    readFailed=NO;
    id chat=jarvisChat();
    id directBtn=jarvisChatCallButton(chat);
    if(directBtn&&!readFailed&&probe()==Idle){
        BOOL ok=pressStartButtonNative(directBtn);
        display(ok?@"Jarvis · 已发起通话":@"Jarvis · 发起通话键未响应");
        return YES;
    }
    NSString *customUrl=loadUserConfig()[@"jarvisUrl"];
    NSURL *spotURL=resolveAppURL(@"Jarvis");
    if([customUrl isKindOfClass:NSString.class]&&customUrl.length){
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:customUrl]];
    }else if(spotURL){
        [NSWorkspace.sharedWorkspace openURL:spotURL];
    }else{
        display(@"本机未找到 ChatGPT Dot (Jarvis)");
        return NO;
    }
    display(@"Jarvis · 正在打开语音面板…");
    __block int tries=0;
    __block BOOL openedDot=NO;
    NSTimer *t=[NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *timer){
        if(++tries>28){
            [timer invalidate];
            display(@"Jarvis · 未找到呼叫键，请查看 ChatGPT Dot 面板");
            return;
        }
        readFailed=NO;
        id chatNow=jarvisChat();
        id db=jarvisChatCallButton(chatNow);
        if(db&&!readFailed){
            [timer invalidate];
            BOOL ok=pressStartButtonNative(db);
            display(ok?@"Jarvis · 已发起通话":@"Jarvis · 呼叫键未响应");
            return;
        }
        BOOL amb=NO;
        id spot=app(@"Jarvis",&amb);
        if(amb||!spot||readFailed)return;
        NSArray *wins=ax(spot,@"AXWindows");
        if(wins.count>=1){
            for(id win in wins){
                NSArray *ctrl=jarvisControls(win);
                if(ctrl){
                    [timer invalidate];
                    BOOL ok=pressStartButtonNative(ctrl.lastObject);
                    display(ok?@"Jarvis · 已按呼叫键":@"Jarvis · 呼叫键未响应");
                    return;
                }
            }
        }
        if((!wins||!wins.count)&&!openedDot){
            id dot=jarvisDot(spot);
            if(dot){
                openedDot=YES;
                AXUIElementPerformAction((__bridge AXUIElementRef)dot,kAXPressAction);
            }
        }
    }];
    (void)t;
    return YES;
}
static BOOL triggerCodexButton(id btn,BOOL preferSpace){
    if(!btn||![ax(btn,@"AXEnabled") isEqual:@YES])return NO;
    BOOL ok=preferSpace?focusAndSpaceElectron(btn):focusAndReturnElectron(btn);
    if(!ok)ok=preferSpace?focusAndReturnElectron(btn):focusAndSpaceElectron(btn);
    if(!ok&&hasAXPressAction(btn))ok=(AXUIElementPerformAction((__bridge AXUIElementRef)btn,kAXPressAction)==kAXErrorSuccess);
    return ok;
}
static BOOL triggerCodexNewChatMenu(id proc,BOOL allowNewWindow){
    if(!proc)return NO;
    NSArray *menuItems=items(ax(proc,@"AXMenuBar"),@"AXMenuItem");
    for(id mi in menuItems){
        if(named(mi,@"新聊天")||named(mi,@"New Chat")){
            if([ax(mi,@"AXEnabled") isEqual:@YES]){
                if(AXUIElementPerformAction((__bridge AXUIElementRef)mi,kAXPressAction)==kAXErrorSuccess)return YES;
            }
        }
    }
    if(allowNewWindow){
        for(id mi in menuItems){
            if(named(mi,@"新建窗口")||named(mi,@"New Window")){
                if([ax(mi,@"AXEnabled") isEqual:@YES]){
                    if(AXUIElementPerformAction((__bridge AXUIElementRef)mi,kAXPressAction)==kAXErrorSuccess)return YES;
                }
            }
        }
    }
    return NO;
}
static BOOL startCodexNative(void){
    NSURL *u=resolveAppURL(@"ChatGPT");
    if(!u){display(@"本机未安装 ChatGPT / Codex");return NO;}
    [NSWorkspace.sharedWorkspace openURL:u];
    display(@"Codex · 正在启动语音…");
    logEvent(@"Codex start begin");
    __block int tries=0;
    __block BOOL openedNewChat=NO;
    __block BOOL clickedOnce=NO;
    __block BOOL triedSpaceFb=NO;
    NSTimer *t=[NSTimer scheduledTimerWithTimeInterval:0.35 repeats:YES block:^(NSTimer *timer){
        if(++tries>26){
            [timer invalidate];
            logEvent([NSString stringWithFormat:@"Codex start timeout clicked=%d newChat=%d agentOnly=%d",clickedOnce,openedNewChat,codexInAgentTabOnly]);
            display(@"未找到 ChatGPT / Codex 语音按钮，请查看主窗口");
            return;
        }
        Call cur=probe();
        if(cur==Codex){
            [timer invalidate];
            cacheLiveCall(Codex);
            logEvent([NSString stringWithFormat:@"Codex voice active tries=%d clicked=%d spaceFb=%d",tries,clickedOnce,triedSpaceFb]);
            display(@"Codex · 已进入语音聊天");
            return;
        }
        if(cur==Idle&&startControl&&[ax(startControl,@"AXEnabled") isEqual:@YES]){
            if(!clickedOnce){
                clickedOnce=YES;
                BOOL ok=triggerCodexButton(startControl,NO);
                logEvent([NSString stringWithFormat:@"Codex startClick return=%d desc=[%@]",ok,ax(startControl,@"AXTitle")?:ax(startControl,@"AXDescription")?:@""]);
                return;
            }
            if(!triedSpaceFb){
                triedSpaceFb=YES;
                BOOL ok=triggerCodexButton(startControl,YES);
                logEvent([NSString stringWithFormat:@"Codex startClick spaceFb=%d",ok]);
                return;
            }
            // Final fallback: direct verified mouse click at button center
            BOOL amb=NO;
            id proc=app(@"ChatGPT",&amb);
            if(proc&&!amb){
                BOOL mc=clickElectronButton(proc,startControl);
                logEvent([NSString stringWithFormat:@"Codex startClick mouseFb=%d",mc]);
            }
            return;
        }
        // Only open a fresh chat if we have NOT yet clicked startControl (never interrupt a connecting voice chat!).
        if(!clickedOnce&&!openedNewChat&&tries>=2){
            BOOL amb=NO;
            id proc=app(@"ChatGPT",&amb);
            if(proc&&!amb){
                NSArray *wins=ax(proc,@"AXWindows");
                if(!wins||!wins.count){
                    openedNewChat=YES;
                    BOOL mc=triggerCodexNewChatMenu(proc,YES);
                    logEvent([NSString stringWithFormat:@"Codex fallback NewWin menu=%d wins=0",mc]);
                }else if(tries>=3){
                    openedNewChat=YES;
                    BOOL mc=triggerCodexNewChatMenu(proc,NO);
                    if(!mc){
                        id sidebarBtn=lastEnabledMatch(buttons(wins.firstObject),@[@"在项目外开启新聊天",@"New chat outside project",@"新聊天",@"New chat"]);
                        if(sidebarBtn)mc=focusAndReturnElectron(sidebarBtn);
                    }
                    logEvent([NSString stringWithFormat:@"Codex fallback NewChat ok=%d wins=%lu",mc,(unsigned long)wins.count]);
                }
            }
        }
    }];
    (void)t;
    return YES;
}
static void logEvent(NSString *line){
    NSString *dir=base();
    NSFileManager *fm=NSFileManager.defaultManager;
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *path=[dir stringByAppendingPathComponent:@"events.log"];
    NSDictionary *attrs=[fm attributesOfItemAtPath:path error:nil];
    NSString *entry=[NSString stringWithFormat:@"%@ %@\n",NSDate.date,line];
    if([attrs fileSize]>65536){[entry writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];return;}
    NSFileHandle *fh=[NSFileHandle fileHandleForWritingAtPath:path];
    if(!fh){[entry writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];return;}
    [fh seekToEndOfFile];[fh writeData:[entry dataUsingEncoding:NSUTF8StringEncoding]];[fh closeFile];
}
static BOOL activateWindowForInput(id button,NSRunningApplication *owner,pid_t pid){
    if(!owner||owner.terminated)return NO;
    id win=ax(button,@"AXWindow");
    if(!owner.active){
        AXUIElementRef appEl=AXUIElementCreateApplication(pid);
        if(appEl){
            AXUIElementSetAttributeValue(appEl,kAXFrontmostAttribute,kCFBooleanTrue);
            CFRelease(appEl);
        }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        [owner activateWithOptions:NSApplicationActivateIgnoringOtherApps];
#pragma clang diagnostic pop
        for(int i=0;i<18&&!owner.active;i++)usleep(6000);
        if(!owner.active&&owner.bundleURL){
            [NSWorkspace.sharedWorkspace openURL:owner.bundleURL];
            for(int i=0;i<30&&!owner.active;i++)usleep(8000);
        }
    }
    if(owner.terminated)return NO;
    // ALWAYS raise and set AXMain on the exact target window AFTER activating the app!
    // In Chromium/Aperitif multi-window apps (ChatGPT/Codex), CGEventPostToPid is ignored unless
    // BOTH the app is active AND the exact voice window is AXMain + raised.
    if(win){
        BOOL alreadyMain=[ax(win,@"AXMain") boolValue];
        AXUIElementSetAttributeValue((__bridge AXUIElementRef)win,kAXMainAttribute,kCFBooleanTrue);
        AXUIElementPerformAction((__bridge AXUIElementRef)win,kAXRaiseAction);
        if(!alreadyMain)usleep(45000);
        else usleep(15000);
    }
    return owner.active&&!owner.terminated;
}
static BOOL focusAndKeyElectron(id button,CGKeyCode keyCode){
    if(!button||![ax(button,@"AXEnabled") isEqual:@YES])return NO;
    pid_t pid=0;
    if(AXUIElementGetPid((__bridge AXUIElementRef)button,&pid)!=kAXErrorSuccess||pid<=0)return NO;
    NSRunningApplication *owner=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if(!owner||owner.terminated)return NO;
    BOOL activated=activateWindowForInput(button,owner,pid);
    if(!activated||owner.terminated)return NO;
    AXError fe=kAXErrorSuccess;
    BOOL focused=[ax(button,@"AXFocused") boolValue];
    if(!focused){
        fe=AXUIElementSetAttributeValue((__bridge AXUIElementRef)button,kAXFocusedAttribute,kCFBooleanTrue);
        for(int i=0;i<24&&![ax(button,@"AXFocused") boolValue];i++)usleep(5000);
        focused=[ax(button,@"AXFocused") boolValue];
    }
    // Note: Chromium/Aperitif updates AXFocused asynchronously; if setErr==kAXErrorSuccess and app is active,
    // still deliver the key after the short settle delay.
    if((!focused&&fe!=kAXErrorSuccess)||!owner.active||owner.terminated)return NO;
    CGEventRef down=CGEventCreateKeyboardEvent(NULL,keyCode,true);
    CGEventRef up=CGEventCreateKeyboardEvent(NULL,keyCode,false);
    CGEventPostToPid(pid,down);
    usleep(12000);
    CGEventPostToPid(pid,up);
    CFRelease(down);CFRelease(up);
    return YES;
}
static BOOL focusAndSpaceElectron(id button){
    return focusAndKeyElectron(button,49);
}
static BOOL focusAndReturnElectron(id button){
    return focusAndKeyElectron(button,36);
}
static BOOL clickElectronButton(id proc,id button){
    if(!proc||!button||![ax(button,@"AXEnabled") isEqual:@YES])return NO;
    pid_t pid=0;
    if(AXUIElementGetPid((__bridge AXUIElementRef)button,&pid)!=kAXErrorSuccess||pid<=0)return NO;
    NSRunningApplication *owner=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if(!owner||owner.terminated)return NO;
    if(!activateWindowForInput(button,owner,pid))return NO;
    CGPoint pt;CGSize sz;
    id pos=ax(button,@"AXPosition"),sizeVal=ax(button,@"AXSize");
    if(!pos||!sizeVal||!AXValueGetValue((__bridge AXValueRef)pos,kAXValueCGPointType,&pt)||
       !AXValueGetValue((__bridge AXValueRef)sizeVal,kAXValueCGSizeType,&sz)||sz.width<=0||sz.height<=0)return NO;
    pt.x+=sz.width/2;pt.y+=sz.height/2;
    AXUIElementRef hit=NULL;
    if(AXUIElementCopyElementAtPosition((__bridge AXUIElementRef)proc,pt.x,pt.y,&hit)!=kAXErrorSuccess||!hit)return NO;
    id el=CFBridgingRelease(hit);
    BOOL matched=NO;
    for(int i=0;i<6&&el;i++,el=ax(el,@"AXParent"))if([el isEqual:button]){matched=YES;break;}
    if(!matched||!owner.active||owner.terminated)return NO;
    // Verified on ChatGPT/Codex Aperitif Chromium: CGEventPostToPid mouse events are ignored,
    // whereas CGEventPost(kCGHIDEventTap) with instant cursor restore triggers React onClick reliably!
    CGEventRef cur=CGEventCreate(NULL);
    CGPoint saved=CGEventGetLocation(cur);
    CFRelease(cur);
    CGEventRef mm=CGEventCreateMouseEvent(NULL,kCGEventMouseMoved,pt,kCGMouseButtonLeft);
    CGEventRef md=CGEventCreateMouseEvent(NULL,kCGEventLeftMouseDown,pt,kCGMouseButtonLeft);
    CGEventRef mu=CGEventCreateMouseEvent(NULL,kCGEventLeftMouseUp,pt,kCGMouseButtonLeft);
    CGEventRef mr=CGEventCreateMouseEvent(NULL,kCGEventMouseMoved,saved,kCGMouseButtonLeft);
    CGEventSetIntegerValueField(md,kCGMouseEventClickState,1);
    CGEventSetIntegerValueField(mu,kCGMouseEventClickState,1);
    CGEventPost(kCGHIDEventTap,mm);usleep(18000);
    CGEventPost(kCGHIDEventTap,md);usleep(30000);
    CGEventPost(kCGHIDEventTap,mu);usleep(18000);
    CGEventPost(kCGHIDEventTap,mr);
    CFRelease(mm);CFRelease(md);CFRelease(mu);CFRelease(mr);
    return YES;
}
static void cacheLiveCall(Call c);
static BOOL startAntigravityAsync(void){
    NSURL *u=resolveAppURL(@"Antigravity");
    if(!u){display(@"本机未安装 Antigravity");return NO;}
    [NSWorkspace.sharedWorkspace openURL:u];
    display(@"Antigravity · 正在启动语音…");
    logEvent(@"Antigravity start begin");
    __block int tries=0;
    NSTimer *t=[NSTimer scheduledTimerWithTimeInterval:.3 repeats:YES block:^(NSTimer *timer){
        if(++tries>24){
            [timer invalidate];
            logEvent(@"Antigravity start timeout");
            display(@"未找到 Antigravity 语音键，请查看主窗口");
            return;
        }
        Call cur=probe();
        if(cur==Antigravity){
            [timer invalidate];
            cacheLiveCall(Antigravity);
            logEvent(@"Antigravity already in voice");
            display(@"Antigravity · 已进入语音模式");
            return;
        }
        if(cur!=Idle||!agStartControl||!agStartWindow)return;
        id btn=agStartControl,win=agStartWindow;
        BOOL amb=NO;
        id proc=app(@"Antigravity",&amb);
        if(amb||!proc||![ax(btn,@"AXEnabled") isEqual:@YES])return;
        [timer invalidate];
        BOOL spaced=focusAndSpaceElectron(btn);
        if(!spaced)spaced=(AXUIElementPerformAction((__bridge AXUIElementRef)btn,kAXPressAction)==kAXErrorSuccess);
        logEvent([NSString stringWithFormat:@"Antigravity fastSpace=%d",spaced]);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,240*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if(probe()==Antigravity){
                cacheLiveCall(Antigravity);
                logEvent(@"Antigravity voice active fastSpace");
                display(@"Antigravity · 已进入语音模式");
                return;
            }
            if(probe()==Idle&&agStartControl&&[agStartWindow isEqual:win]){
                BOOL ret=focusAndReturnElectron(agStartControl);
                logEvent([NSString stringWithFormat:@"Antigravity returnFallback=%d",ret]);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                    BOOL active=(probe()==Antigravity);
                    if(active)cacheLiveCall(Antigravity);
                    logEvent([NSString stringWithFormat:@"Antigravity afterReturn active=%d",active]);
                    display(active?@"Antigravity · 已进入语音模式":@"Antigravity · 未确认进入语音，请查看窗口");
                });
            }
        });
    }];
    (void)t;
    return YES;
}
static BOOL pressAntigravityStart(void){
    return startAntigravityAsync();
}
static BOOL volume(int delta,BOOL readOnly){
    AudioObjectPropertyAddress a={kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal,0};
    AudioDeviceID device=0;UInt32 size=sizeof device;
    if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&a,0,NULL,&size,&device))return NO;
    a=(AudioObjectPropertyAddress){kAudioHardwareServiceDeviceProperty_VirtualMainVolume,kAudioObjectPropertyScopeOutput,0};
    Float32 value=0;Boolean allowed=false;
    if(AudioObjectGetPropertyData(device,&a,0,NULL,&size,&value)||AudioObjectIsPropertySettable(device,&a,&allowed)||!allowed)return NO;
    if(readOnly)return YES;
    value=fmin(1,fmax(0,value+delta/16.0));
    if(AudioObjectSetPropertyData(device,&a,0,NULL,size,&value))return NO;
    display([NSString stringWithFormat:@"音量   %.0f%%",value*100]);return YES;
}
static BOOL launch(NSString *entry){
    NSString *path=[base().stringByDeletingLastPathComponent stringByAppendingPathComponent:entry];
    return [[NSFileManager defaultManager] fileExistsAtPath:path]&&[NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:path]];
}
static double now(void){return NSProcessInfo.processInfo.systemUptime;}
static double guardUntil;
#import "Continuity.h"
static void activateSkydiveVoice(void){
    __block int tries=0;
    NSTimer *t=[NSTimer scheduledTimerWithTimeInterval:.35 repeats:YES block:^(NSTimer *timer){
        if(++tries>20){[timer invalidate];display(@"Skydive · 未找到开启语音按钮，请查看窗口");return;}
        BOOL amb=NO;
        id proc=app(@"Skydive",&amb);
        if(amb||!proc)return;
        for(id w in ax(proc,@"AXWindows")){
            if(!named(w,@"Skydive Launcher"))continue;
            id speak=unique(buttons(w),@[@"Speak to Skydive",@"Start Voice"]);
            if(speak&&[ax(speak,@"AXEnabled") isEqual:@YES]){
                if(AXUIElementPerformAction((__bridge AXUIElementRef)speak,kAXPressAction)==kAXErrorSuccess){
                    [timer invalidate];
                    display(@"Skydive · 已开启语音监听");
                }
                return;
            }
        }
        for(id entry in items(ax(proc,@"AXMenuBar"),@"AXMenuItem")){
            if(named(entry,@"Start Voice")&&[ax(entry,@"AXEnabled") isEqual:@YES]){
                if(AXUIElementPerformAction((__bridge AXUIElementRef)entry,kAXPressAction)==kAXErrorSuccess){
                    [timer invalidate];
                    display(@"Skydive · 已开启语音监听");
                }
                return;
            }
        }
    }];
    (void)t;
}
static void waitThenLaunch(NSString *appName,NSString *appPath,NSString *launcher,NSArray *readyLabels){
    [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:appPath]];
    display([appName stringByAppendingString:@" · 正在启动应用…"]);
    __block int tries=0;
    NSTimer *t=[NSTimer scheduledTimerWithTimeInterval:.5 repeats:YES block:^(NSTimer *timer){
        if(++tries>20){
            [timer invalidate];
            launch(launcher);
            return;
        }
        BOOL amb=NO;
        id proc=app(appName,&amb);
        if(amb||!proc)return;
        for(id w in ax(proc,@"AXWindows")){
            NSArray *b=buttons(w);
            for(NSString *lbl in readyLabels){
                if(has(b,lbl)){
                    [timer invalidate];
                    launch(launcher);
                    return;
                }
            }
        }
    }];
    (void)t;
}
static BOOL helperConflict(void);
static NSArray *musePrompt(id process);
static BOOL pressMuseButton(id button);
static NSTimer *museAutoTimer;
static void watchMuseAutoConfirm(void){
    [museAutoTimer invalidate];
    __block int tries=0;
    museAutoTimer=[NSTimer scheduledTimerWithTimeInterval:.25 repeats:YES block:^(NSTimer *timer){
        if(++tries>48){[timer invalidate];museAutoTimer=nil;return;}
        Call cur=probe();
        if(cur==Muse){
            [timer invalidate];museAutoTimer=nil;
            cacheLiveCall(Muse);
            logEvent(@"Muse autoWatch connected");
            display(@"Muse · 已接通语音");
            return;
        }
        BOOL amb=NO;
        readFailed=NO;
        id proc=app(@"Muse",&amb);
        if(amb||!proc||readFailed)return;
        // Bring Muse frontmost if the exact Chinese call confirmation alert is waiting.
        NSArray *match=musePrompt(proc);
        if(!match){
            // Also check when Muse is open with 1 window and exact alert but not yet frontmost.
            NSArray *wins=ax(proc,@"AXWindows");
            if(wins.count==1&&[ax(wins.firstObject,@"AXTitle") isEqual:@"Muse"]&&has(buttons(wins.firstObject),@"发起通话")){
                pid_t pid=0;
                if(AXUIElementGetPid((__bridge AXUIElementRef)proc,&pid)==kAXErrorSuccess&&pid>0){
                    NSRunningApplication *a=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
                    [a activateWithOptions:0];
                }
                match=musePrompt(proc);
            }
        }
        if(match&&!helperConflict()){
            id confirmBtn=match[2];
            if([ax(confirmBtn,@"AXEnabled") isEqual:@YES]){
                BOOL ok=pressMuseButton(confirmBtn);
                logEvent([NSString stringWithFormat:@"Muse autoConfirm AXPress=%d",ok]);
                if(!ok)focusAndReturnElectron(confirmBtn);
                display(@"Muse · 已自动确认发起通话");
                // Keep watching briefly so we cache the live Muse call once connected.
            }
        }
    }];
}
static BOOL startSelected(NSUUID *request,id<DialCallChannel> __autoreleasing *channel){
    if(!request||!channel)return NO;
    *channel=nil;
    switch(state.selected){
        case Codex:return startCodexNative();
        case Jarvis:return startJarvisNative();
        case Skydive:return startSkydiveNative();
        case Grok:return startGrokNative();
        case Muse:return startMuseNative();
        case Antigravity:return pressAntigravityStart();
        default:return NO;
    }
}
#import "Session.h"
#import "CurrentCall.h"
#import "JarvisPanel.h"
#import "MusePrompt.h"
// The exact alert itself blocks dialing, but isn't an active call.
static BOOL helperConflict(void){
    checkingMuseOffer=YES;
    Call seen=probe();
    checkingMuseOffer=NO;
    return seen!=Idle;
}
static BOOL pressMuseButton(id button){
    return AXUIElementPerformAction((__bridge AXUIElementRef)button,kAXPressAction)==kAXErrorSuccess;
}
#import "MuseOffer.h"
static NSArray *museBaseline(void){
    BOOL multiple=NO;
    readFailed=NO;
    id p=app(@"Muse",&multiple);
    if(!p||multiple)return nil;
    NSArray *wins=ax(p,@"AXWindows");
    id w=wins.firstObject;
    if(wins.count!=1||![ax(w,@"AXTitle") isEqual:@"Muse"]||[ax(w,@"AXModal") boolValue])return nil;
    NSArray *b=buttons(w);
    id opener=unique(b,@[@"呼叫助手"]);
    if(!opener||has(b,@"发起通话")||![ax(opener,@"AXEnabled") isEqual:@YES]||readFailed)return nil;
    return @[p,w];
}
// A receipt can trigger a narrowly scoped start continuation, never control a call.
static void feedback(NSArray *prior){
    (void)prior;
    clearSession();
}
static void showSetupWizard(void);
static void promptAccessibilitySystemSettings(void);
static void handle(Input key){
    if(museInput(key))return;
    BOOL turn=key==Left||key==Right;
    if(!state.visible&&sessionInput(key))return;
    if(!turn&&now()<guardUntil&&!(key==Cross&&state.visible))return;
    if(!turn)guardUntil=now()+.16;
    double eventTime=now();

    // Zero-friction mode when Accessibility is NOT yet granted:
    // Opening/closing/rotating the 3D Fluid Dial and adjusting system volume NEVER require Accessibility!
    // Only when confirming a voice call do we pop the 1-click Setup & Repair Wizard.
    if(!AXIsProcessTrusted()){
        if(turn){
            if(!state.visible){
                if(!volume(key==Left?-1:1,NO))display(@"此输出设备不支持调音");
            }else{
                state.selected=(state.selected+TargetCount+(key==Left?-1:1))%TargetCount;
                display(nil);
            }
            return;
        }
        if(key==Cross){
            if(state.visible){
                state.selected=state.last;state.visible=NO;
                [dismiss invalidate];stopDialAnimation();[panel orderOut:nil];
            }else{
                showSetupWizard();
                display(@"请先在向导中开启辅助功能，即可挂断与控制通话");
            }
            return;
        }
        if(!state.visible&&(key==Push||key==Menu)){
            state.visible=YES;
            display(nil);
            return;
        }
        if(state.visible&&(key==Push||key==Menu||key==Confirm)){
            state.visible=NO;
            [dismiss invalidate];stopDialAnimation();[panel orderOut:nil];
            showSetupWizard();
            promptAccessibilitySystemSettings();
            return;
        }
        return;
    }

    // Confirm key when menu is closed and no offer/prompt is active: never mute, never block.
    if(key==Confirm&&!state.visible){
        display(@"✓ 仅用于确认弹框 · 当前无待确认项");
        return;
    }
    // Ultra-fast cached live-call path (<5ms): avoids rescanning all 6 apps when toggling mute/hangup.
    if(!turn&&!state.visible&&fastVerifyCachedCall()){
        logEvent([NSString stringWithFormat:@"fastHit c=%d key=%d",cachedCall,key]);
        currentInput(cachedCall,key,eventTime);
        return;
    }
    Call c=Unknown;
    if(!turn&&!(key==Cross&&state.visible)){
        c=probe();
        if(c>=Codex){cacheLiveCall(c);currentInput(c,key,eventTime);return;}
        clearCachedCall();
        if(watch&&!ready){
            if(key==Cross&&target==Jarvis){
                clearSession();display(@"已取消圆盘的后续尝试，请查看 Jarvis");return;
            }
            display(@"正在核对呼叫，请稍候");return;
        }
        // Only double-probe when menu is visible and about to dial; opening menu needs 1 probe.
        if(c==Idle&&state.visible){
            c=probe();
            if(c>=Codex){currentInput(c,Menu,eventTime);return;}
        }
        if(c==Unknown){
            if(!state.visible&&(key==Push||key==Menu)){
                // Never block opening the dial due to a transient read warning; fall back to Idle for Show.
                c=Idle;
            }else{
                state.visible=NO;state.selected=state.last;
                if(deniedApp){
                    NSString *reason=[deniedApp isEqual:@"Jarvis"]?@"ChatGPT Dot":deniedApp;
                    showPanel([NSString stringWithFormat:@"请在辅助功能中允许 VibeVoice Dial 控制 %@",reason],YES);
                }else display(@"通话或弹框状态不明确，未操作");
                return;
            }
        }
        if(key==Cross){
            display(@"未看到通话控件，请先展开通话面板");return;
        }
    }
    Effect effect=step(&state,key,c,eventTime);
    if(!turn)logEvent([NSString stringWithFormat:@"key=%d live=%d sel=%d vis=%d eff=%d agDenied=%d",key,c,state.selected,state.visible,effect,antigravityDenied]);
    switch(effect){
        case Show:display(nil);break;
        case Close:[dismiss invalidate];stopDialAnimation();[panel orderOut:nil];break;
        case Ignore:break;
        case Wait:display(@"请稍候，再操作");break;
        case Blocked:
            display(@"检测到通话或窗口冲突，未拨号");
            break;
        case Volume:if(!volume(key==Left?-1:1,NO))display(@"此输出设备不支持调音");break;
        case Dial:{
            if(state.selected==Antigravity&&antigravityDenied){
                state.selected=state.last;
                showSetupWizard();
                showPanel(@"请在辅助功能中允许 VibeVoice Dial 控制 Antigravity",YES);
                break;
            }
            NSArray *prior=state.selected==Muse?museBaseline():nil;
            prepareRequest((Call)state.selected);
            id<DialCallChannel> channel=nil;
            BOOL sent=startSelected(requestID,&channel);
            if(!sent){
                clearSession();
                state.selected=state.last;
                break;
            }
            requested(&state,now());
            if(!channel){
                guardUntil=now()+.6;
                feedback(prior);
                break;
            }
            callChannel=channel;
            watchRequest();
            display([names[state.selected] stringByAppendingString:@" · 已请求呼叫，等待核对"]);break;
        }
    }
}
static void au05OnInput(Input key){ handle(key); }
static void au05Log(NSString *line){ logEvent(line); }
static NSStatusItem *gStatusItem=nil;
static NSMenuItem *gStatusLine=nil;
static NSMenuItem *gAxLine=nil;
static NSMenuItem *gQuitStudioItem=nil;
static NSMenuItem *gHotkeyItem=nil;
static NSMenuItem *gBreathItem=nil;
static NSMenuItem *gLoginItem=nil;
static NSString *launchAgentPath(void){
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents/local.clear.vibevoice.dial.plist"];
}
static BOOL loginItemEnabled(void){
    return [NSFileManager.defaultManager fileExistsAtPath:launchAgentPath()];
}
static void setLoginItemEnabled(BOOL enable){
    NSString *lp=launchAgentPath();
    NSFileManager *fm=NSFileManager.defaultManager;
    if(!enable){
        [fm removeItemAtPath:lp error:nil];
    }else{
        [fm createDirectoryAtPath:lp.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *exe=NSBundle.mainBundle.executablePath;
        if(exe.length){
            NSDictionary *plist=@{
                @"Label":@"local.clear.vibevoice.dial",
                @"ProgramArguments":@[exe],
                @"RunAtLoad":@YES,
                @"KeepAlive":@YES,
                @"ThrottleInterval":@1,
                @"ProcessType":@"Interactive"
            };
            [plist writeToFile:lp atomically:YES];
        }
    }
}
#import "SetupWizard.h"
static void updateStatusMenu(void){
    if(!gStatusLine)return;
    if(au05StudioBlockingWithoutProfile()){
        gStatusLine.title=@"AU05: ⚠️ 被 Ulanzi Studio 占用（无圆盘配置）";
    }else{
        NSString *mode=!au05IsConnected()?@"未插接收器":!au05IsMicLinked()?@"自动休眠中（按键唤醒）":au05IsStandalone()?@"独立直连":@"兼容 Ulanzi";
        if(au05BatteryPct>=0){
            gStatusLine.title=[NSString stringWithFormat:@"AU05: %@ · %@%d%%",mode,au05Charging?@"充电 ":@"",au05BatteryPct];
        }else{
            gStatusLine.title=[NSString stringWithFormat:@"AU05: %@",mode];
        }
    }
    if(gAxLine){
        gAxLine.title=AXIsProcessTrusted()?@"辅助功能: ✅ 已生效":@"辅助功能: ❌ 未授权/签名失效（点下方向导修复）";
    }
    if(gQuitStudioItem){
        gQuitStudioItem.hidden=!au05UlanziStudioRunning();
    }
    if(gHotkeyItem)gHotkeyItem.state=gHotKeyEnabled?NSControlStateValueOn:NSControlStateValueOff;
    if(gBreathItem)gBreathItem.state=gBreathingEnabled?NSControlStateValueOn:NSControlStateValueOff;
    if(gLoginItem)gLoginItem.state=loginItemEnabled()?NSControlStateValueOn:NSControlStateValueOff;
}
static void au05OnStateChanged(void){
    updateStatusMenu();
    if(gWizardWin&&gWizardWin.visible)refreshSetupWizard();
    if(state.visible&&panel&&panel.visible)overlayDirty=YES;
}
@interface Delegate:NSObject<NSApplicationDelegate,NSMenuDelegate> @end
@implementation Delegate
-(void)menuWillOpen:(NSMenu *)__unused menu{
    updateStatusMenu();
}
static dispatch_source_t gSigTermSrc=nil,gSigIntSrc=nil;
static void installSignalWatchdog(void){
    signal(SIGTERM,SIG_IGN);
    signal(SIGINT,SIG_IGN);
    gSigTermSrc=dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL,SIGTERM,0,dispatch_get_main_queue());
    dispatch_source_set_event_handler(gSigTermSrc,^{
        logEvent(@"Signal SIGTERM received -> releasing HID & exiting 1 for KeepAlive respawn");
        stopBreathWatch();
        au05StopHID();
        _exit(1);
    });
    dispatch_resume(gSigTermSrc);
    gSigIntSrc=dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL,SIGINT,0,dispatch_get_main_queue());
    dispatch_source_set_event_handler(gSigIntSrc,^{
        logEvent(@"Signal SIGINT received -> releasing HID & exiting 1 for KeepAlive respawn");
        stopBreathWatch();
        au05StopHID();
        _exit(1);
    });
    dispatch_resume(gSigIntSrc);
}
-(void)applicationDidFinishLaunching:(NSNotification *)note{
    (void)note;
    [NSProcessInfo.processInfo disableSuddenTermination];
    [NSProcessInfo.processInfo disableAutomaticTermination:@"AU05 HID hardware driver"];
    installSignalWatchdog();
    logEvent([NSString stringWithFormat:@"Dial v12.4 launched pid=%d",getpid()]);
    BOOL noTakeover=[NSProcessInfo.processInfo.arguments containsObject:@"--no-hid-takeover"];
    BOOL forceWizard=[NSProcessInfo.processInfo.arguments containsObject:@"--wizard"];
    initGlobalHotKeyFromDefaults();
    au05StartHID(noTakeover);
    gStatusItem=[NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    gStatusItem.button.title=@"✦";
    gStatusItem.button.toolTip=@"VibeVoice Dial v12.4";
    NSMenu *m=[NSMenu new];
    m.delegate=self;
    NSMenuItem *hdr=[[NSMenuItem alloc] initWithTitle:@"VibeVoice Dial v12.4（全兼容省电自愈版）" action:nil keyEquivalent:@""];
    hdr.enabled=NO;[m addItem:hdr];
    gStatusLine=[[NSMenuItem alloc] initWithTitle:@"AU05: 探测中…" action:nil keyEquivalent:@""];
    gStatusLine.enabled=NO;[m addItem:gStatusLine];
    gAxLine=[[NSMenuItem alloc] initWithTitle:@"辅助功能: 检测中…" action:nil keyEquivalent:@""];
    gAxLine.enabled=NO;[m addItem:gAxLine];
    gQuitStudioItem=[m addItemWithTitle:@"一键退出 Ulanzi Studio 并接管 AU05" action:@selector(quitStudioNow:) keyEquivalent:@""];
    gQuitStudioItem.target=self;
    [m addItemWithTitle:@"立即重新接管 AU05（重置按键与灯光）" action:@selector(reTakeoverNow:) keyEquivalent:@""].target=self;
    [m addItem:NSMenuItem.separatorItem];
    [m addItemWithTitle:@"打开圆盘 (⌃⌥Space)" action:@selector(openDial:) keyEquivalent:@""].target=self;
    [m addItemWithTitle:@"环境与权限自检向导…" action:@selector(openWizard:) keyEquivalent:@""].target=self;
    [m addItemWithTitle:@"修复辅助功能失效（一键重置签名）" action:@selector(resetAccess:) keyEquivalent:@""].target=self;
    [m addItem:NSMenuItem.separatorItem];
    gHotkeyItem=[m addItemWithTitle:@"启用快捷键 ⌃⌥Space 呼出圆盘" action:@selector(toggleHotkeyMenu:) keyEquivalent:@""];
    gHotkeyItem.target=self;
    gBreathItem=[m addItemWithTitle:@"通话时旋钮光环呼吸" action:@selector(toggleBreath:) keyEquivalent:@""];
    gBreathItem.target=self;
    gLoginItem=[m addItemWithTitle:@"登录时自动启动" action:@selector(toggleLogin:) keyEquivalent:@""];
    gLoginItem.target=self;
    [m addItem:NSMenuItem.separatorItem];
    // IMPORTANT: Never bind Cmd+Q ("q") here — an accidental Cmd+Q while status/wizard is focused must never kill the AU05 driver!
    [m addItemWithTitle:@"退出 VibeVoice Dial" action:@selector(quitApp:) keyEquivalent:@""].target=self;
    gStatusItem.menu=m;
    updateStatusMenu();
    // Pre-compile Metal fluid pipeline off the main thread so the 1st dial pop has 0ms shader lag.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{ initMetalCore(); });
    // Auto-pop Setup Wizard ONLY if setup/repair is needed (missing Accessibility or Ulanzi Studio blocking without profile).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,900*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if(forceWizard||!AXIsProcessTrusted()||au05StudioBlockingWithoutProfile()){
            showSetupWizard();
        }
        if(AXIsProcessTrusted()){
            Call c=probe();
            if(c>=Codex)cacheLiveCall(c);
        }
    });
}
-(void)applicationWillTerminate:(NSNotification *)note{
    (void)note;
    logEvent(@"applicationWillTerminate -> releasing HID");
    stopBreathWatch();
    if(gHotKeyRef){UnregisterEventHotKey(gHotKeyRef);gHotKeyRef=NULL;}
    au05StopHID();
}
-(void)openDial:(id)sender{(void)sender;state.visible=YES;display(nil);}
-(void)openWizard:(id)sender{(void)sender;showSetupWizard();}
-(void)reTakeoverNow:(id)sender{
    (void)sender;
    logEvent(@"Manual re-takeover requested from status menu");
    if(gHidDev){
        gHidAuthed=NO;gHidTakenOver=NO;gActiveBtnMask=0;
        au05SendAuth();
        display(@"正在重新握手并接管 AU05 按键与灯光…");
    }else{
        display(@"未检测到 AU05 USB 接收器，请检查连接");
    }
}
-(void)quitStudioNow:(id)sender{
    (void)sender;
    au05QuitUlanziStudio();
    display(@"正在退出 Ulanzi Studio 并接管 AU05…");
}
-(void)toggleHotkeyMenu:(id)sender{
    (void)sender;
    applyGlobalHotKey(!gHotKeyEnabled);
    updateStatusMenu();
}
-(void)toggleBreath:(id)sender{(void)sender;au05SetBreathingEnabled(!gBreathingEnabled);updateStatusMenu();}
-(void)resetAccess:(id)sender{
    (void)sender;
    showSetupWizard();
    resetAndPromptAccessibilityTCC();
}
-(void)toggleLogin:(id)sender{
    (void)sender;
    setLoginItemEnabled(!loginItemEnabled());
    updateStatusMenu();
}
-(void)quitApp:(id)sender{
    (void)sender;
    logEvent(@"User explicitly clicked Quit VibeVoice Dial in menu");
    NSTask *t=[NSTask new];
    t.executableURL=[NSURL fileURLWithPath:@"/bin/launchctl"];
    t.arguments=@[@"bootout",[NSString stringWithFormat:@"gui/%d/local.clear.vibevoice.dial",(int)getuid()]];
    [t launchAndReturnError:nil];
    [NSApp terminate:nil];
}
-(void)application:(NSApplication *)app openFiles:(NSArray *)files{
    for(NSString *file in files){
        if(![file.stringByDeletingLastPathComponent isEqual:base()]||![file.pathExtension isEqual:@"vvdialau05"])continue;
        NSUInteger k=[@[@"left",@"right",@"push",@"menu",@"cross",@"confirm"] indexOfObject:file.lastPathComponent.stringByDeletingPathExtension];
        if(k!=NSNotFound)handle((Input)k);
    }
    [app replyToOpenOrPrint:NSApplicationDelegateReplySuccess];
}
@end
static NSString *shortStr(id v){
    if(![v isKindOfClass:NSString.class])return @"";
    NSString *s=[(NSString *)v stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    return s.length>80?[s substringToIndex:80]:s;
}
static void dumpNode(id e,int depth,int *budget){
    if(!e||depth>44||--*budget<0)return;
    NSString *role=shortStr(ax(e,@"AXRole"));
    if([role isEqual:@"AXStaticText"]||[role isEqual:@"AXTextArea"]||[role isEqual:@"AXTextField"])return;
    NSString *title=shortStr(ax(e,@"AXTitle"));
    NSString *desc=shortStr(ax(e,@"AXDescription"));
    NSString *ident=shortStr(ax(e,@"AXIdentifier"));
    NSString *subrole=shortStr(ax(e,@"AXSubrole"));
    BOOL interesting=[@[@"AXWindow",@"AXSheet",@"AXDialog",@"AXButton",@"AXCheckBox",@"AXMenuButton",@"AXPopUpButton",@"AXRadioButton",@"AXMenuItem",@"AXMenuBarItem",@"AXHeading"] containsObject:role];
    if(interesting){
        id en=ax(e,@"AXEnabled");
        printf("d=%d role=%s sub=%s en=%d id=[%s] title=[%s] desc=[%s]\n",
               depth,role.UTF8String,subrole.UTF8String,[en boolValue],
               ident.UTF8String,title.UTF8String,desc.UTF8String);
    }
    for(id c in ax(e,@"AXChildren"))dumpNode(c,depth+1,budget);
}
int main(int argc,char **argv){@autoreleasepool{
    [NSApplication sharedApplication];
    names=@[@"Codex",@"Jarvis",@"Skydive",@"Grok Bot",@"Muse",@"Antigravity"];
    NSArray *appKeys=@[@"ChatGPT",@"Jarvis",@"Skydive",@"Grok",@"Muse",@"Antigravity"];
    NSArray *fallbackSymbols=@[@"terminal.fill",@"waveform.circle.fill",@"paperplane.circle.fill",@"bolt.circle.fill",@"music.mic.circle.fill",@"sparkles"];
    NSMutableArray *images=[NSMutableArray array];
    for(NSUInteger idx=0;idx<appKeys.count;idx++){
        NSImage *icon=(idx==Jarvis)?[NSBundle.mainBundle imageForResource:@"Jarvis"]:nil;
        if(!icon){
            NSURL *u=resolveAppURL(appKeys[idx]);
            if(u)icon=[NSWorkspace.sharedWorkspace iconForFile:u.path];
        }
        if(!icon){
            icon=[NSImage imageWithSystemSymbolName:fallbackSymbols[idx] accessibilityDescription:names[idx]];
        }
        if(!icon)icon=[[NSImage alloc] initWithSize:NSMakeSize(128,128)];
        icon.size=NSMakeSize(128,128);
        [images addObject:icon];
    }
    icons=images;
    colors=@[
        [NSColor colorWithSRGBRed:.20 green:.96 blue:.77 alpha:1],
        [NSColor colorWithSRGBRed:1.0 green:.36 blue:.64 alpha:1],
        [NSColor colorWithSRGBRed:.22 green:.91 blue:1.0 alpha:1],
        [NSColor colorWithSRGBRed:1.0 green:.62 blue:.26 alpha:1],
        [NSColor colorWithSRGBRed:.73 green:.51 blue:1.0 alpha:1],
        [NSColor colorWithSRGBRed:.36 green:.61 blue:1.0 alpha:1]
    ];
    if(argc==3&&!strcmp(argv[1],"--dump")){
        diagnose=YES;
        NSString *name=@(argv[2]);
        sourceApp=name;
        BOOL duplicate=NO;
        id proc=app(name,&duplicate);
        printf("target=%s trusted=%d duplicate=%d found=%d installed=%d\n",name.UTF8String,AXIsProcessTrusted(),duplicate,!!proc,resolveAppURL(name)!=nil);
        if(!proc||duplicate)return 0;
        readFailed=NO;
        NSArray *wins=ax(proc,@"AXWindows");
        printf("wins=%ld readFailed=%d\n",wins?(long)wins.count:-1,readFailed);
        int budget=5000;
        for(id w in wins){printf("--- WINDOW ---\n");dumpNode(w,0,&budget);}
        id extra=ax(proc,@"AXExtrasMenuBar");
        if(extra){printf("--- EXTRAS ---\n");dumpNode(extra,0,&budget);}
        printf("remainingBudget=%d\n",budget);
        return 0;
    }
    if(argc==2&&!strcmp(argv[1],"--check")){
        diagnose=YES;
        for(NSString *name in @[@"ChatGPT",@"Jarvis",@"Grok",@"Muse",@"Skydive",@"Antigravity"]){
            sourceApp=name;
            BOOL duplicate=NO;
            id proc=app(name,&duplicate);
            NSURL *inst=resolveAppURL(name);
            readFailed=NO;
            printf("%s=%s ",name.UTF8String,duplicate?"ambiguous":proc?(ax(proc,@"AXWindows")?"ok":"headless"):(inst?"installed":"absent"));
        }
        Call seen=probe();
        id previousStop=liveStop,previousWindow=liveWindow,previousSky=skyButton;
        Call repeated=probe();
        BOOL same=seen>=Codex&&seen==repeated&&[previousStop isEqual:liveStop]&&[previousWindow isEqual:liveWindow]&&
            (seen!=Skydive||[previousSky isEqual:skyButton]);
        BOOL canEnd=same&&currentUsable(seen,HangUp,currentButton(seen,HangUp))&&!readFailed;
        Action micAction=currentAction(seen,Push,NO,micState(liveMic));
        BOOL canMute=same&&micAction!=NoAction&&currentUsable(seen,micAction,liveMic)&&!readFailed;
        printf("agStart=%d codexStart=%d codexAgentOnly=%d ",!!agStartControl,!!startControl,codexInAgentTabOnly);
        printf("micUsable=%d repeated=%d same=%d endUsable=%d ",canMute,repeated,same,canEnd);
        printf("targets=%lu trusted=%d live=%d readFailed=%d stop=%d mic=%d muted=%d\n",(unsigned long)names.count,AXIsProcessTrusted(),seen,readFailed,!!liveStop,!!liveMic,micState(liveMic));return 0;
    }
    if(argc==2&&!strcmp(argv[1],"--access")){
        promptAccessibilitySystemSettings();
        return 0;
    }
    if(argc==2&&!strcmp(argv[1],"--reset-access")){
        resetAndPromptAccessibilityTCC();
        return 0;
    }
    if(argc==2&&!strcmp(argv[1],"--probe")){
        Call c=probe();
        NSString *report=[NSString stringWithFormat:@"trusted=%d live=%d start=%d agStart=%d stop=%d mic=%d muted=%d volumeCapable=%d owned=0\n",AXIsProcessTrusted(),c,c==Idle&&startControl!=nil,c==Idle&&agStartControl!=nil,c>=0&&liveStop!=nil,c>=0&&liveMic!=nil,c>=0?micState(liveMic):-1,volume(0,YES)];
        printf("%s",report.UTF8String);
        [report writeToFile:[base() stringByAppendingPathComponent:@"probe.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];return 0;
    }
    if(argc==2&&!strcmp(argv[1],"--selftest")){
        BOOL mtlOk=initMetalCore();
        BOOL axOk=AXIsProcessTrusted();
        au05StartHID(YES);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,1.6,false);
        int installedCount=0;
        for(NSString *k in appKeys)if(resolveAppURL(k))installedCount++;
        printf("version=12.4 metal=%d trusted=%d hidConnected=%d micLinked=%d studioRunning=%d studioBlocking=%d battery=%d lightsLoaded=%d installedApps=%d/6\n",
               mtlOk,axOk,au05IsConnected(),au05IsMicLinked(),au05UlanziStudioRunning(),au05StudioBlockingWithoutProfile(),
               au05BatteryPct,gLightsLoaded,installedCount);
        BOOL pass=mtlOk&&axOk&&(!au05IsConnected()||!au05IsMicLinked()||(au05BatteryPct>=0&&gLightsLoaded));
        au05StopHID();
        return pass?0:1;
    }
    if(argc==2&&!strcmp(argv[1],"--hid-probe")){
        au05StartHID(YES);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode,1.5,false);
        printf("hidConnected=%d micLinked=%d standalone=%d studioRunning=%d studioBlocking=%d battery=%d charging=%d lightsLoaded=%d origMode=%d origKnobType=%d\n",
               au05IsConnected(),au05IsMicLinked(),au05IsStandalone(),au05UlanziStudioRunning(),au05StudioBlockingWithoutProfile(),
               au05BatteryPct,au05Charging,gLightsLoaded,gOrigLightMode,gOrigKnobWorkType);
        au05StopHID();
        return 0;
    }
    if(argc>=2&&!strcmp(argv[1],"--preview")){
        state.visible=YES;
        if(argc>=4)state.selected=MAX(0,MIN(TargetCount-1,atoi(argv[3])));
        if(argc>=5)au05BatteryPct=atoi(argv[4]);
        animPos=(double)state.selected;animOpen=1.0;animInit=YES;fluidTime=2.4;
        NSImage *img=[[NSImage alloc] initWithSize:NSMakeSize(580,580)];
        [img lockFocus];[[[Face alloc]initWithFrame:NSMakeRect(0,0,580,580)] drawRect:NSZeroRect];[img unlockFocus];
        [[[NSBitmapImageRep imageRepWithData:img.TIFFRepresentation] representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:(argc>=3?@(argv[2]):[base() stringByAppendingPathComponent:@"preview.png"]) atomically:YES];return 0;
    }
    // Single-instance guard: avoid two Dial processes competing on the AU05 HID channel.
    NSString *myBid=NSBundle.mainBundle.bundleIdentifier;
    if(myBid.length){
        pid_t me=getpid();
        for(NSRunningApplication *other in [NSRunningApplication runningApplicationsWithBundleIdentifier:myBid]){
            if(other.processIdentifier!=me&&!other.terminated){
                logEvent([NSString stringWithFormat:@"Single-instance guard: existing pid=%d -> exiting",other.processIdentifier]);
                return 0;
            }
        }
    }
    static Delegate *delegate;delegate=[Delegate new];NSApp.delegate=delegate;
    [NSApp run];return 0;
}}
