#import <AudioToolbox/AudioToolbox.h>
#import <Cocoa/Cocoa.h>
#import <CoreAudio/CoreAudio.h>
#import "State.h"
#import "AX.h"
#import "Panel.h"

static NSString *base(void){return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/VibeVoice/Dial"];}
#import "CallScan.h"
static BOOL pressCodexStart(void){
    // Re-read the same control immediately before pressing: it may now be a stop button.
    id e=startControl,w=startWindow;
    if(!w||!e||![ax(e,@"AXWindow") isEqual:w])return NO;
    NSArray *b=buttons(w);
    NSArray *allowed=@[@"开始新的语音聊天",@"Start new voice chat"];
    if(!codexWindow(w,b)||![unique(b,allowed) isEqual:e])return NO;
    NSString *title=ax(e,@"AXTitle"),*desc=ax(e,@"AXDescription");
    if((title&&![title isKindOfClass:NSString.class])||(desc&&![desc isKindOfClass:NSString.class]))return NO;
    BOOL validTitle=title.length&&[allowed containsObject:title];
    BOOL validDesc=desc.length&&[allowed containsObject:desc];
    if((title.length&&!validTitle)||(desc.length&&!validDesc)||(!validTitle&&!validDesc))return NO;
    return [ax(e,@"AXEnabled") boolValue]&&!readFailed&&
        AXUIElementPerformAction((__bridge AXUIElementRef)e,kAXPressAction)==kAXErrorSuccess;
}
static void logEvent(NSString *line){
    NSString *path=[base() stringByAppendingPathComponent:@"events.log"];
    NSFileManager *fm=NSFileManager.defaultManager;
    NSDictionary *attrs=[fm attributesOfItemAtPath:path error:nil];
    NSString *entry=[NSString stringWithFormat:@"%@ %@\n",NSDate.date,line];
    if([attrs fileSize]>65536){[entry writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];return;}
    NSFileHandle *fh=[NSFileHandle fileHandleForWritingAtPath:path];
    if(!fh){[entry writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];return;}
    [fh seekToEndOfFile];[fh writeData:[entry dataUsingEncoding:NSUTF8StringEncoding]];[fh closeFile];
}
static BOOL focusAndKeyElectron(id button,CGKeyCode keyCode){
    if(!button||![ax(button,@"AXEnabled") isEqual:@YES])return NO;
    pid_t pid=0;
    if(AXUIElementGetPid((__bridge AXUIElementRef)button,&pid)!=kAXErrorSuccess||pid<=0)return NO;
    NSRunningApplication *owner=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if(!owner||owner.terminated)return NO;
    if(!owner.active){
        id win=ax(button,@"AXWindow");
        if(win)AXUIElementPerformAction((__bridge AXUIElementRef)win,kAXRaiseAction);
        [owner activateWithOptions:0];
        for(int i=0;i<35&&!owner.active;i++)usleep(6000);
    }
    if(!owner.active||owner.terminated)return NO;
    if(![ax(button,@"AXFocused") boolValue]){
        if(AXUIElementSetAttributeValue((__bridge AXUIElementRef)button,kAXFocusedAttribute,kCFBooleanTrue)!=kAXErrorSuccess)return NO;
        for(int i=0;i<20&&![ax(button,@"AXFocused") boolValue];i++)usleep(5000);
    }
    if(![ax(button,@"AXFocused") boolValue]||!owner.active||owner.terminated)return NO;
    CGEventRef down=CGEventCreateKeyboardEvent(NULL,keyCode,true);
    CGEventRef up=CGEventCreateKeyboardEvent(NULL,keyCode,false);
    CGEventPostToPid(pid,down);
    usleep(8000);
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
    [owner activateWithOptions:0];
    for(int i=0;i<15&&!owner.active;i++)usleep(25000);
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
    for(int t=kCGEventLeftMouseDown;t<=kCGEventLeftMouseUp;t++){
        CGEventRef ev=CGEventCreateMouseEvent(NULL,t,pt,kCGMouseButtonLeft);
        CGEventSetIntegerValueField(ev,kCGMouseEventClickState,1);
        CGEventPostToPid(pid,ev);CFRelease(ev);
        usleep(40000);
    }
    return YES;
}
static void cacheLiveCall(Call c);
static void startAntigravityAsync(void){
    [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:@"/Applications/Antigravity.app"]];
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
}
static BOOL pressAntigravityStart(void){
    startAntigravityAsync();
    return YES;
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
        if(++tries>20){[timer invalidate];return;}
        BOOL amb=NO;
        id proc=app(@"Skydive",&amb);
        if(amb||!proc)return;
        for(id w in ax(proc,@"AXWindows")){
            if(!named(w,@"Skydive Launcher"))continue;
            id speak=unique(buttons(w),@[@"Speak to Skydive"]);
            if(speak&&[ax(speak,@"AXEnabled") isEqual:@YES]){
                if(AXUIElementPerformAction((__bridge AXUIElementRef)speak,kAXPressAction)==kAXErrorSuccess){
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
    // Legacy launchers and AX start return no per-call capability.
    // Do not synthesize one from an app, timestamp or .status file.
    *channel=nil;
    switch(state.selected){
        case Codex:return pressCodexStart();
        case Jarvis:return launch(@"Jarvis-start.app");
        case Skydive:{
            BOOL ok=launch(@"Skydive-start.app");
            if(ok)activateSkydiveVoice();
            return ok;
        }
        case Grok:{
            BOOL amb=NO;
            if(!app(@"Grok",&amb)&&!amb){
                waitThenLaunch(@"Grok",@"/Applications/Grok Bot.app",@"Grok-start.app",@[@"发起语音聊天",@"Start voice chat"]);
                return YES;
            }
            return launch(@"Grok-start.app");
        }
        case Muse:{
            BOOL amb=NO;
            watchMuseAutoConfirm();
            if(!app(@"Muse",&amb)&&!amb){
                waitThenLaunch(@"Muse",@"/Applications/Muse.app",@"Muse-start.app",@[@"呼叫助手"]);
                return YES;
            }
            return launch(@"Muse-start.app");
        }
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
    if(target==Antigravity){clearSession();return;}
    if(target==Codex){clearSession();display(@"Codex · 已按语音键，请查看窗口");return;}
    NSString *title=names[target],*tag=target==Grok?@"Grok":title;
    display([title stringByAppendingString:@" · 已交给启动器"]);
    watch=[NSTimer scheduledTimerWithTimeInterval:.4 repeats:YES block:^(NSTimer *timer){
        if(timer!=watch)return;
        if(museChoices){
            if(!currentMuseOffer())closeMuseOffer();
            else museObserved=now();
            return;
        }
        NSDictionary *data=receipt();
        NSString *line=data[@"line"];
        NSString *code=[[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsSeparatedByString:@" "].lastObject;
        NSString *ending=[NSString stringWithFormat:@" %@ start %@\n",tag,code];
        BOOL fresh=code.length&&![code isEqual:@"dry-ready"]&&freshReceipt(line,ending,![baseline isEqual:data],began,[data[@"time"] timeIntervalSinceReferenceDate],wall());
        if(!fresh&&now()<state.retryAfter)return;
        NSString *msg=@"未确认接通，请查看助手";
        if(fresh){
            if(target==Jarvis&&([code isEqual:@"no-panel"]||[code isEqual:@"no-jarvis-control"])){
                recoverJarvisPanel(data);return;
            }
            if(target==Muse&&[code isEqual:@"unverified"]&&offerMuse(prior,data))return;
            if([code isEqual:@"started"]){
                state.retryAfter=now()+1;
                // Pre-warm live call handle cache once right after connect so the 1st mute/hangup hits the 3ms fast path.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                    Call liveNow=probe();
                    if(liveNow>=Codex)cacheLiveCall(liveNow);
                });
            }
            NSDictionary *tips=@{@"started":@"启动器报告已启动",@"busy":@"启动器忙或已有通话",
                @"already-active":@"已有通话",@"needs-accessibility":@"启动器需要辅助功能授权",
                @"unverified":@"未确认接通，请查看助手",@"no-jarvis-control":@"未找到 Jarvis 呼叫键",@"wrong-thread":@"未找到 Jarvis 聊天",@"no-muse-call-button":@"请返回 Muse 主聊天页"};
            msg=tips[code]?:([code rangeOfCharacterFromSet:
                [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz-"] invertedSet]].location==NSNotFound&&code.length<=28?code:msg);
        }
        clearSession();
        if(!state.visible)display([NSString stringWithFormat:@"%@ · %@",title,msg]);
    }];
}
static void handle(Input key){
    if(museInput(key))return;
    BOOL turn=key==Left||key==Right;
    if(!state.visible&&sessionInput(key))return;
    if(!turn&&now()<guardUntil&&!(key==Cross&&state.visible))return;
    if(!turn)guardUntil=now()+.16;
    double eventTime=now();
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
    BOOL direct=state.selected==Codex;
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
            state.visible=NO;state.selected=state.last;
            if(deniedApp){
                NSString *reason=[deniedApp isEqual:@"Jarvis"]?@"ChatGPT Dot":deniedApp;
                showPanel([NSString stringWithFormat:@"请在辅助功能中允许 VibeVoice Dial 控制 %@",reason],YES);
            }else display(AXIsProcessTrusted()?@"通话或弹框状态不明确，未操作":@"请在辅助功能中允许 VibeVoice Dial");
            return;
        }
        if(key==Cross){
            display(@"未看到通话控件，请先展开通话面板");return;
        }
        if(direct&&state.visible&&eventTime>=state.retryAfter){
            [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:@"/Applications/ChatGPT.app"]];
            c=probe();
        }
    }
    Effect effect=step(&state,key,c,eventTime);
    if(!turn)logEvent([NSString stringWithFormat:@"key=%d live=%d sel=%d vis=%d eff=%d agDenied=%d",key,c,state.selected,state.visible,effect,antigravityDenied]);
    switch(effect){
        case Show:display(nil);break;
        case Close:[dismiss invalidate];[panel orderOut:nil];break;
        case Ignore:break;
        case Wait:display(@"请稍候，再操作");break;
        case Blocked:
            if(direct&&!AXIsProcessTrusted()){
                state.visible=NO;state.selected=state.last;display(@"请在辅助功能中允许 VibeVoice Dial，再重试");
            }else display(direct?[names[state.selected] stringByAppendingString:@" · 无法确认空闲，未拨号"]:@"检测到通话或窗口冲突，未拨号");
            break;
        case Volume:if(!volume(key==Left?-1:1,NO))display(@"此输出设备不支持调音");break;
        case Dial:{
            if(state.selected==Antigravity&&antigravityDenied){
                state.selected=state.last;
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
                display(direct?[NSString stringWithFormat:@"未找到 %@ 独立语音键，请查看主窗口",names[state.selected]]:@"未能打开启动器");break;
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
@interface Delegate:NSObject<NSApplicationDelegate> @end
@implementation Delegate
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
    if(!e||depth>36||--*budget<0)return;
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
    NSMutableArray *images=[NSMutableArray array];
    for(NSString *path in @[@"/Applications/ChatGPT.app",@"/Applications/ChatGPT.app/Contents/Resources/Spot.app",skyPath(),@"/Applications/Grok Bot.app",@"/Applications/Muse.app",@"/Applications/Antigravity.app"]){
        NSImage *icon=images.count==Jarvis?[NSBundle.mainBundle imageForResource:@"Jarvis"]:nil;
        if(!icon)icon=[NSWorkspace.sharedWorkspace iconForFile:path];
        icon.size=NSMakeSize(128,128);[images addObject:icon];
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
        printf("target=%s trusted=%d duplicate=%d found=%d\n",name.UTF8String,AXIsProcessTrusted(),duplicate,!!proc);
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
            readFailed=NO;
            printf("%s=%s ",name.UTF8String,duplicate?"ambiguous":!proc?"absent":ax(proc,@"AXWindows")?"ok":"unreadable");
        }
        Call seen=probe();
        id previousStop=liveStop,previousWindow=liveWindow,previousSky=skyButton;
        Call repeated=probe();
        BOOL same=seen>=Codex&&seen==repeated&&[previousStop isEqual:liveStop]&&[previousWindow isEqual:liveWindow]&&
            (seen!=Skydive||[previousSky isEqual:skyButton]);
        BOOL canEnd=same&&currentUsable(seen,HangUp,currentButton(seen,HangUp))&&!readFailed;
        Action micAction=currentAction(seen,Push,NO,micState(liveMic));
        BOOL canMute=same&&micAction!=NoAction&&currentUsable(seen,micAction,liveMic)&&!readFailed;
        printf("micUsable=%d ",canMute);
        printf("repeated=%d same=%d endUsable=%d ",repeated,same,canEnd);
        printf("targets=%lu trusted=%d live=%d readFailed=%d stop=%d mic=%d muted=%d\n",(unsigned long)names.count,AXIsProcessTrusted(),seen,readFailed,!!liveStop,!!liveMic,micState(liveMic));return 0;
    }
    if(argc==2&&!strcmp(argv[1],"--access")){
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt:@YES});
        return 0;
    }
    if(argc==2&&!strcmp(argv[1],"--probe")){
        Call c=probe();
        NSString *report=[NSString stringWithFormat:@"trusted=%d live=%d start=%d stop=%d mic=%d muted=%d volumeCapable=%d owned=0\n",AXIsProcessTrusted(),c,c==Idle&&startControl!=nil,c>=0&&liveStop!=nil,c>=0&&liveMic!=nil,c>=0?micState(liveMic):-1,volume(0,YES)];
        printf("%s",report.UTF8String);
        [report writeToFile:[base() stringByAppendingPathComponent:@"probe.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];return 0;
    }
    if(argc>=2&&!strcmp(argv[1],"--preview")){
        state.visible=YES;
        if(argc>=4)state.selected=MAX(0,MIN(TargetCount-1,atoi(argv[3])));
        animPos=(double)state.selected;animOpen=1.0;animInit=YES;fluidTime=2.4;
        NSImage *img=[[NSImage alloc] initWithSize:NSMakeSize(580,580)];
        [img lockFocus];[[[Face alloc]initWithFrame:NSMakeRect(0,0,580,580)] drawRect:NSZeroRect];[img unlockFocus];
        [[[NSBitmapImageRep imageRepWithData:img.TIFFRepresentation] representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:(argc>=3?@(argv[2]):[base() stringByAppendingPathComponent:@"preview.png"]) atomically:YES];return 0;
    }
    static Delegate *delegate;delegate=[Delegate new];NSApp.delegate=delegate;
    [NSApp run];return 0;
}}
