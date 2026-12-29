#import "MuseLabels.h"
// Explicit user policy: a physical press addresses the unique live call, even
// if started manually. No session is inferred from a previous request.
static id currentButton(Call c,Action action){
    if(action!=HangUp)return liveMic;
    if(c==Skydive)return skyButton;
    return c==Grok&&grokMenu?grokMenu:liveStop;
}
static BOOL exactCommand(id e,NSArray *labels){
    BOOL found=NO;
    for(NSString *k in @[@"AXTitle",@"AXDescription"]){
        id v=ax(e,k);
        if(!v||[v isEqual:@""])continue;
        if(![labels containsObject:v])return NO;
        found=YES;
    }
    return found;
}
static BOOL currentUsable(Call c,Action action,id button){
    if(!button||![ax(button,@"AXEnabled") isEqual:@YES])return NO;
    if(action==HangUp&&c==Skydive)
        return [button isEqual:skyButton]&&[ax(button,@"AXRole") isEqual:@"AXButton"]&&
            named(liveWindow,@"Skydive Launcher")&&exactCommand(skyButton,@[@"Stop Skydive"])&&
            [ax(skyButton,@"AXWindow") isEqual:liveWindow]&&[ax(skyButton,@"AXEnabled") isEqual:@YES];
    if(action==HangUp&&c==Grok&&grokMenu)
        return [ax(button,@"AXRole") isEqual:@"AXMenuItem"]&&exactCommand(button,@[@"结束语音聊天",@"End Voice Chat"])&&
               [ax(liveStop,@"AXWindow") isEqual:liveWindow];
    if(![ax(button,@"AXWindow") isEqual:liveWindow])return NO;
    if(action!=HangUp&&c==Muse&&![ax(button,@"AXIdentifier") isEqual:@"voice-call-microphone-control"])return NO;
    if(action!=HangUp)return (exactCommand(button,muteLabels(action==Restore,c))||
        ([ax(button,@"AXRole") isEqual:@"AXCheckBox"]&&exactCommand(button,muteLabels(NO,c))))&&
        proposed(Push,micState(button))==action;
    switch(c){
        case Muse:return [ax(button,@"AXIdentifier") isEqual:@"voice-call-end-control"]&&
            museEndLabel(button);
        case Grok:return exactCommand(button,@[@"挂断",@"Hang up"]);
        case Jarvis:return exactCommand(button,@[@"End call",@"Cancel call"]);
        case Codex:return exactCommand(button,codexStopLabels());
        case Antigravity:return exactCommand(button,agStopLabels());
        default:return NO;
    }
}
static void au05ApplyBreathing(BOOL active);
static void startBreathWatch(void);
static void stopBreathWatch(void);
static Call cachedCall=Idle;
static id cachedWindow,cachedStop,cachedMic,cachedSky,cachedGrokMenu;
static void clearCachedCall(void){
    cachedCall=Idle;cachedWindow=cachedStop=cachedMic=cachedSky=cachedGrokMenu=nil;
    stopBreathWatch();
    au05ApplyBreathing(NO);
}
static void cacheLiveCall(Call c){
    if(c>=Codex&&c<TargetCount&&liveWindow&&liveStop){
        cachedCall=c;cachedWindow=liveWindow;cachedStop=liveStop;cachedMic=liveMic;cachedSky=skyButton;cachedGrokMenu=grokMenu;
        au05ApplyBreathing(YES);
        startBreathWatch();
    }else clearCachedCall();
}
static BOOL fastVerifyCachedCall(void){
    if(cachedCall<Codex||cachedCall>=TargetCount||!cachedWindow||!cachedStop||!AXIsProcessTrusted())return NO;
    readFailed=NO;
    sourceApp=names[cachedCall];
    if(![ax(cachedWindow,@"AXRole") isEqual:@"AXWindow"])return NO;
    liveWindow=cachedWindow;liveStop=cachedStop;liveMic=cachedMic;skyButton=cachedSky;grokMenu=cachedGrokMenu;
    id stopBtn=currentButton(cachedCall,HangUp);
    if(!currentUsable(cachedCall,HangUp,stopBtn)||readFailed){clearCachedCall();return NO;}
    if(liveMic){
        if(![ax(liveMic,@"AXWindow") isEqual:liveWindow]||![ax(liveMic,@"AXEnabled") isEqual:@YES]||micState(liveMic)<0||readFailed){
            liveMic=nil;
        }
    }
    // If React/UI replaced the mic node inside the same live window, refresh ONLY this window (~20ms) instead of rescanning all 6 apps.
    if(!liveMic&&cachedCall!=Skydive&&cachedCall!=Muse){
        readFailed=NO;
        NSMutableArray *b=[NSMutableArray array],*chk=[NSMutableArray array];
        collectTwo(liveWindow,@"AXButton",@"AXCheckBox",b,chk,0);
        NSArray *controls=[b arrayByAddingObjectsFromArray:chk];
        NSArray *labels=[muteLabels(NO,cachedCall) arrayByAddingObjectsFromArray:muteLabels(YES,cachedCall)];
        NSArray *allMicLabels=[labels arrayByAddingObject:@"麦克风静音"];
        liveMic=(cachedCall==Antigravity)?firstEnabledMatch(controls,allMicLabels):
                (cachedCall==Codex)?lastEnabledMatch(controls,allMicLabels):unique(controls,allMicLabels);
        if([liveMic isEqual:liveStop]||micState(liveMic)<0)liveMic=nil;
        cachedMic=liveMic;
    }
    return !readFailed;
}
static void currentInput(Call c,Input key,double beganRead){
    BOOL wasMenu=state.visible;
    state.visible=NO;state.selected=state.last;
    NSString *name=names[c];
    cacheLiveCall(c);
    if(key==Confirm){
        display(@"✓ 仅用于确认弹框 · 静音请按旋钮或话筒键");return;
    }
    Action action=currentAction(c,key,wasMenu,micState(liveMic));
    if(action==NoAction){
        NSString *hint=liveMic?@"按旋钮切换静音 · × 挂断":@"× 挂断 · 无可用静音键";
        showPanel([NSString stringWithFormat:@"%@ 通话中 · %@",name,hint],YES);return;
    }
    id w=liveWindow,stop=liveStop,button=currentButton(c,action),sky=skyButton;
    // Fast direct handle re-verification (<3ms) instead of rescanning all 6 apps a second time.
    readFailed=NO;
    BOOL ok=button&&w&&stop&&currentUsable(c,action,button)&&!readFailed&&
        (c!=Skydive||[sky isEqual:skyButton])&&
        (action==HangUp||proposed(Push,micState(button))==action)&&
        (now()-beganRead<=2.5);
    if(!ok){
        NSString *why=action==HangUp?@"未确认挂断键":@"未确认静音键";
        display([NSString stringWithFormat:@"%@ · %@，未操作",name,why]);return;
    }
    clearSession();
    // Remember frontmost app so muting/hanging up a background call can seamlessly return focus once verified.
    NSRunningApplication *prevApp=NSWorkspace.sharedWorkspace.frontmostApplication;
    pid_t targetPid=0;
    AXUIElementGetPid((__bridge AXUIElementRef)button,&targetPid);
    void (^restorePrevApp)(void)=^{
        if(prevApp&&!prevApp.terminated&&prevApp.processIdentifier!=targetPid&&prevApp.processIdentifier!=getpid()){
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            [prevApp activateWithOptions:NSApplicationActivateIgnoringOtherApps];
#pragma clang diagnostic pop
        }
    };
    // Instant HUD feedback before dispatching key/press so response feels immediate.
    display([name stringByAppendingString:action==HangUp?@" · 正在挂断…":action==Silence?@" · 静音":@" · 恢复麦克风"]);
    // ChatGPT/Codex (Aperitif Chromium), Antigravity (Electron), and Grok are web-rendered apps where
    // AXUIElementPerformAction(kAXPressAction) often returns kAXErrorSuccess as a silent no-op!
    BOOL directElectron=(c==Codex||c==Antigravity||c==Grok);
    BOOL sent=NO;
    if(c==Grok&&action==HangUp){
        sent=focusAndReturnElectron(liveStop);
        if(!sent)sent=focusAndSpaceElectron(liveStop);
        if(!sent&&grokMenu)sent=AXUIElementPerformAction((__bridge AXUIElementRef)grokMenu,kAXPressAction)==kAXErrorSuccess;
        if(!sent)sent=launch(@"Grok-stop.app");
        logEvent([NSString stringWithFormat:@"current grokHangupDirect sent=%d stopDesc=[%@]",sent,ax(liveStop,@"AXDescription")?:@""]);
    }else if(directElectron){
        sent=focusAndReturnElectron(button);
        if(!sent)sent=focusAndSpaceElectron(button);
        if(!sent&&hasAXPressAction(button))sent=AXUIElementPerformAction((__bridge AXUIElementRef)button,kAXPressAction)==kAXErrorSuccess;
        logEvent([NSString stringWithFormat:@"current fastElectron c=%d act=%d sent=%d micDesc=[%@]",
                  c,action,sent,ax(button,@"AXTitle")?:ax(button,@"AXDescription")?:@""]);
    }else{
        sent=hasAXPressAction(button)&&AXUIElementPerformAction((__bridge AXUIElementRef)button,kAXPressAction)==kAXErrorSuccess;
        if(!sent)sent=focusAndReturnElectron(button)||focusAndSpaceElectron(button);
        if(!sent&&action==HangUp&&c==Skydive)sent=launch(@"Skydive-stop.app");
        if(!sent&&action==HangUp&&c==Muse)sent=launch(@"Muse-stop.app");
        logEvent([NSString stringWithFormat:@"current c=%d act=%d axPress=%d micDesc=[%@]",
                  c,action,sent,ax(button,@"AXTitle")?:ax(button,@"AXDescription")?:@""]);
    }
    guardUntil=now()+.22;
    state.retryAfter=guardUntil;
    double ticket=guardUntil;
    if(!sent){display([name stringByAppendingString:@" · 控件未响应，请在助手内操作"]);return;}
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if(ticket!=guardUntil||watch||state.visible)return;
        // Fast check on the exact handle first (~2ms) before falling back to full probe.
        if(action!=HangUp&&cachedCall==c&&cachedMic&&[w isEqual:cachedWindow]){
            readFailed=NO;
            int m=micState(cachedMic);
            if(!readFailed&&m==(action==Silence?1:0)){
                guardUntil=now()+.06;
                logEvent([NSString stringWithFormat:@"current doneInstant c=%d act=%d",c,action]);
                display([NSString stringWithFormat:@"%@ · %@",name,action==Silence?@"麦克风已静音":@"麦克风已恢复"]);
                restorePrevApp();
                return;
            }
        }
        Call after=probe();
        if(after>=Codex)cacheLiveCall(after);else clearCachedCall();
        BOOL done=action==HangUp?(after==Idle):
            (after==c&&[w isEqual:liveWindow]&&[stop isEqual:liveStop]&&
             micState(liveMic)==(action==Silence?1:0)&&!readFailed);
        if(done){
            guardUntil=now()+.06;
            logEvent([NSString stringWithFormat:@"current doneFast c=%d act=%d",c,action]);
            display([NSString stringWithFormat:@"%@ · %@",name,
                     action==HangUp?@"已检测到空闲":action==Silence?@"麦克风已静音":@"麦克风已恢复"]);
            restorePrevApp();
            return;
        }
        // Single fallback if Return did not flip state on Electron: try Space once.
        if(directElectron&&after==c&&[w isEqual:liveWindow]){
            id curBtn=currentButton(c,action);
            BOOL fb2=curBtn&&currentUsable(c,action,curBtn)&&focusAndSpaceElectron(curBtn);
            logEvent([NSString stringWithFormat:@"current electronSpaceFb=%d c=%d act=%d",fb2,c,action]);
            if(fb2){
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,240*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                    if(ticket!=guardUntil||watch||state.visible)return;
                    Call after2=probe();
                    if(after2>=Codex)cacheLiveCall(after2);else clearCachedCall();
                    BOOL done2=action==HangUp?(after2==Idle):
                        (after2==c&&[w isEqual:liveWindow]&&[stop isEqual:liveStop]&&
                         micState(liveMic)==(action==Silence?1:0)&&!readFailed);
                    if(!done2&&after2==c&&[w isEqual:liveWindow]){
                        id curBtn2=currentButton(c,action);
                        BOOL amb=NO;
                        id proc=app(c==Codex?@"ChatGPT":names[c],&amb);
                        if(proc&&!amb&&curBtn2&&currentUsable(c,action,curBtn2)&&clickElectronButton(proc,curBtn2)){
                            logEvent([NSString stringWithFormat:@"current electronMouseFb=1 c=%d act=%d",c,action]);
                            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,240*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                                if(ticket!=guardUntil||watch||state.visible)return;
                                Call after3=probe();
                                if(after3>=Codex)cacheLiveCall(after3);else clearCachedCall();
                                NSString *m3;
                                if(action==HangUp)m3=after3==Idle?@"已检测到空闲":@"未确认挂断，请查看助手";
                                else if(after3==c&&[w isEqual:liveWindow]&&[stop isEqual:liveStop]&&
                                        micState(liveMic)==(action==Silence?1:0)&&!readFailed)
                                    m3=action==Silence?@"麦克风已静音":@"麦克风已恢复";
                                else m3=@"未确认静音状态，请查看助手";
                                display([NSString stringWithFormat:@"%@ · %@",name,m3]);
                                restorePrevApp();
                            });
                            return;
                        }
                    }
                    NSString *msg;
                    if(action==HangUp)msg=after2==Idle?@"已检测到空闲":@"未确认挂断，请查看助手";
                    else if(after2==c&&[w isEqual:liveWindow]&&[stop isEqual:liveStop]&&
                            micState(liveMic)==(action==Silence?1:0)&&!readFailed)
                        msg=action==Silence?@"麦克风已静音":@"麦克风已恢复";
                    else msg=@"未确认静音状态，请查看助手";
                    display([NSString stringWithFormat:@"%@ · %@",name,msg]);
                    restorePrevApp();
                });
                return;
            }
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,280*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if(ticket!=guardUntil||watch||state.visible)return;
            Call after2=probe();
            if(after2>=Codex)cacheLiveCall(after2);else clearCachedCall();
            NSString *msg;
            if(action==HangUp)msg=after2==Idle?@"已检测到空闲":@"未确认挂断，请查看助手";
            else if(after2==c&&[w isEqual:liveWindow]&&[stop isEqual:liveStop]&&
                    micState(liveMic)==(action==Silence?1:0)&&!readFailed)
                msg=action==Silence?@"麦克风已静音":@"麦克风已恢复";
            else msg=@"未确认静音状态，请查看助手";
            display([NSString stringWithFormat:@"%@ · %@",name,msg]);
            restorePrevApp();
        });
    });
}
