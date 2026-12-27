// One outstanding request. A helper receipt is corroboration, never a session ID.
// Keep AX handles only as vetoes. A fresh physical confirmation is always required.
#import "Continuity.h"
static id<DialCallChannel> callChannel;
static NSUUID *requestID,*sessionID,*offeredID;
static Call target=Unknown;
static NSTimer *watch;
static double began,lastTick;
static NSString *receiptPath,*suffix;
static NSDictionary *baseline,*accepted;
static id originalWindow,boundWindow,boundStop,offeredControl;
static Offer offer;
static BOOL ready;
static double wall(void){return NSDate.timeIntervalSinceReferenceDate;}
static AXObserverRef lifetime;
static BOOL invalidated;
static void lostElement(AXObserverRef sender,AXUIElementRef __unused element,
                        CFStringRef __unused notification,void * __unused context){
    if(sender==lifetime)invalidated=YES;
}
static void observeLifetime(void){
    // Missing registration revokes the candidate. A successful registration
    // still cannot prove that the session is continuous.
    pid_t pid=0;
    if(AXUIElementGetPid((__bridge AXUIElementRef)boundWindow,&pid)!=kAXErrorSuccess||
       AXObserverCreate(pid,lostElement,&lifetime)!=kAXErrorSuccess){
        invalidated=YES;return;
    }
    for(id element in @[boundWindow,boundStop])
        if(AXObserverAddNotification(lifetime,(__bridge AXUIElementRef)element,
                                  kAXUIElementDestroyedNotification,NULL)!=kAXErrorSuccess){
            invalidated=YES;return;
        }
    CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(lifetime),kCFRunLoopCommonModes);
}

static NSDictionary *receipt(void){
    if(!receiptPath)return nil;
    NSFileManager *fs=NSFileManager.defaultManager;
    NSDictionary *meta=[fs attributesOfItemAtPath:receiptPath error:nil];
    if(![meta[NSFileType] isEqual:NSFileTypeRegular]||[meta fileSize]>512)return nil;
    NSString *line=[NSString stringWithContentsOfFile:receiptPath encoding:NSUTF8StringEncoding error:nil];
    NSDictionary *after=[fs attributesOfItemAtPath:receiptPath error:nil];
    if(!line||![meta[NSFileSystemFileNumber] isEqual:after[NSFileSystemFileNumber]]||
       ![meta.fileModificationDate isEqual:after.fileModificationDate])return nil;
    return @{@"line":line,@"time":meta.fileModificationDate,@"inode":meta[NSFileSystemFileNumber]};
}
static void clearSession(void){
    if(lifetime){
        CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(lifetime),kCFRunLoopCommonModes);
        CFRelease(lifetime);lifetime=NULL;
    }
    invalidated=NO;
    callChannel=nil;requestID=sessionID=offeredID=nil;
    if(offer.action){[dismiss invalidate];[panel orderOut:nil];}
    [watch invalidate];watch=nil;
    target=Unknown;ready=NO;offer=(Offer){0};
    offeredControl=originalWindow=boundWindow=boundStop=nil;
    receiptPath=suffix=nil;baseline=accepted=nil;
}
static void prepareRequest(Call c){
    clearSession();target=c;requestID=[NSUUID UUID];
    if(c==Codex)originalWindow=startWindow;
    else if(c==Antigravity)originalWindow=agStartWindow;
    else{
        NSString *name=c==Grok?@"Grok":names[c];
        receiptPath=[base().stringByDeletingLastPathComponent stringByAppendingPathComponent:
                     [name stringByAppendingString:@"-start.status"]];
        suffix=[NSString stringWithFormat:@" %@ start started\n",name];
        baseline=receipt();
    }
    began=lastTick=wall();
}
static BOOL receiptMatches(void){
    return target==Codex||target==Antigravity||[accepted isEqual:receipt()];
}
static BOOL intact(void){
    // Never follow a persistent menu alone or substitute a new window.
    if(invalidated||!boundWindow||!boundStop||!receiptMatches()||
       !bindingMatches(callChannel,requestID,target,sessionID))return NO;
    readFailed=NO;
    BOOL ok=[ax(boundWindow,@"AXRole") isEqual:@"AXWindow"]&&[ax(boundStop,@"AXEnabled") boolValue];
    if(target==Skydive){
        BOOL ambiguous=NO;
        id process=app(@"Skydive",&ambiguous);
        ok=ok&&!ambiguous&&[ax(process,@"AXWindows") containsObject:boundWindow]&&
            named(boundWindow,@"Skydive Launcher")&&(named(boundStop,@"Stop Voice")||named(boundStop,@"Stop Skydive and Hide Composer")||named(boundStop,@"Stop Skydive"));
    }
    else ok=ok&&[ax(boundStop,@"AXWindow") isEqual:boundWindow]&&
        (target==Codex?(firstEnabledMatch(@[boundStop],codexStopLabels())!=nil):
         target==Jarvis?(named(boundStop,@"End call")||named(boundStop,@"Cancel call")):
         target==Grok?(named(boundStop,@"挂断")||named(boundStop,@"Hang up")):
         target==Antigravity?(firstEnabledMatch(@[boundStop],agStopLabels())!=nil):named(boundStop,@"结束通话"));
    return ok&&!readFailed;
}
static BOOL revalidate(void){
    return ready&&probe()==target&&[boundWindow isEqual:liveWindow]&&
        [boundStop isEqual:liveStop]&&intact();
}
static void tick(void){
    double t=wall(),elapsed=t-began,gap=t-lastTick;lastTick=t;
    if(gap<0||gap>2.5){clearSession();return;}
    if(ready){
        if(!intact()){clearSession();return;}
        if(offer.action&&t-offer.shown>5){offer=(Offer){0};offeredControl=nil;offeredID=nil;}
        return;
    }
    if(elapsed<0||elapsed>12){clearSession();display(@"无法核对呼叫，请在助手内操作");return;}
    Call c=probe();
    if(c==Unknown||(c!=Idle&&c!=target)){clearSession();return;}
    if(boundWindow&&(c==Idle||![boundWindow isEqual:liveWindow]||![boundStop isEqual:liveStop])){
        clearSession();return;
    }
    if(c==target&&!boundWindow){
        sessionID=[[callChannel currentIDForRequest:requestID target:target] copy];
        if(!sessionID){clearSession();return;}
        boundWindow=liveWindow;boundStop=liveStop;
        observeLifetime();
    }
    if(invalidated||(boundWindow&&!bindingMatches(callChannel,requestID,target,sessionID))){
        clearSession();return;
    }
    if(target!=Codex&&target!=Antigravity){
        NSDictionary *r=receipt();
        if(accepted&&![r isEqual:accepted]){clearSession();return;}
        if(r&&![r isEqual:baseline]){
            NSString *line=r[@"line"];
            double stamp=[r[@"time"] timeIntervalSinceReferenceDate];
            if(stamp<began||stamp>wall()){clearSession();return;}
            // Grok temporarily writes its preflight result to the same file.
            if(freshReceipt(line,suffix,![r isEqual:baseline],began,stamp,wall()))accepted=r;
            else if(target!=Grok||![line hasSuffix:@" Grok start dry-ready\n"]){clearSession();return;}
        }
    }
    if(c==Idle){
        if(accepted)clearSession(); // Never attach a later call to an earlier success.
        return;
    }
    if((target==Codex||target==Antigravity)&&![originalWindow isEqual:liveWindow]){clearSession();return;}
    if(!candidateAllowed(target,c,wall()-began,[originalWindow isEqual:liveWindow],accepted!=nil))return;
    if(!intact()){clearSession();return;}
    ready=YES;
    display([names[target] stringByAppendingString:@" · 短按切换麦克风，× 挂断，均需确认"]);
}
static void watchRequest(void){
    watch=[NSTimer scheduledTimerWithTimeInterval:.65 repeats:YES block:^(NSTimer *timer){
        if(timer==watch)tick();
    }];
}
static id endControl(void){
    return target==Grok&&grokMenu?grokMenu:liveStop;
}
static BOOL usable(id control,Action action){
    if(!control||![ax(control,@"AXEnabled") boolValue])return NO;
    if(action==HangUp){
        if(target==Grok&&grokMenu)return [control isEqual:grokMenu]&&
            (named(control,@"结束语音聊天")||named(control,@"End Voice Chat"))&&!readFailed;
        return [control isEqual:boundStop]&&!readFailed;
    }
    return [ax(control,@"AXWindow") isEqual:boundWindow]&&
           proposed(Push,micState(control))==action&&!readFailed;
}
static BOOL sessionInput(Input key){
    if(!ready)return NO;
    double t=wall();
    if(t<lastTick||t-lastTick>2.5){clearSession();return YES;}
    if(offer.action){
        Action expected=offer.action;
        NSUUID *confirmationID=offeredID;offeredID=nil;
        id control=offeredControl;
        offeredControl=nil;
        BOOL confirming=(key==Menu||key==Confirm)&&panel.visible&&t-offer.shown>=.5&&t-offer.shown<=5;
        BOOL matches=confirming&&revalidate();
        id current=expected==HangUp?endControl():liveMic;
        Action observed=expected==HangUp?HangUp:proposed(Push,micState(current));
        matches=matches&&[control isEqual:current]&&usable(current,expected)&&!invalidated&&wall()-lastTick<=2.5;
        Action action=consume(&offer,key,target,matches,observed,wall());
        if(!action){
            if(confirming&&!matches)clearSession();
            display(@"已取消，未操作");return YES;
        }
        BOOL sent=!invalidated&&applyBound(callChannel,requestID,target,sessionID,confirmationID,action);
        guardUntil=now()+1;
        if(action==HangUp||!sent)clearSession();
        if(!sent)display(@"控件未响应，请在助手内操作");
        else if(action==HangUp){
            display(@"已请求挂断");
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,850*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if(!watch&&!state.visible&&now()<guardUntil)
                    display(probe()==Idle?@"已检测到空闲":@"未确认挂断，请查看助手");
            });
        }
        else{
            NSTimer *ticket=watch;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if(ticket!=watch)return;
                if(!revalidate()){clearSession();display(@"无法核对麦克风状态");return;}
                int muted=micState(liveMic);
                if(readFailed||muted!=(action==Silence))display(@"未确认切换，请查看助手");
                else display(muted?@"麦克风已静音":@"麦克风已恢复");
            });
        }
        return YES;
    }
    if(key==Left||key==Right)return NO;
    if(now()<guardUntil)return YES;
    if(!revalidate()){clearSession();display(@"通话状态已变化，未操作");return YES;}
    if(key==Menu){display(@"短按切换麦克风，× 挂断，再按圆盘键确认");return YES;}
    Action a=proposed(key,micState(liveMic));
    id control=a==HangUp?endControl():liveMic;
    if(!a||!usable(control,a)){display(@"控件不明确，未操作");return YES;}
    offeredControl=control;offeredID=[sessionID copy];
    offer=(Offer){target,a,wall()};
    NSString *verb=a==HangUp?@"挂断":a==Silence?@"静音":@"恢复麦克风";
    showPanel([NSString stringWithFormat:@"%@ · %@？5 秒内按圆盘键确认，其他键取消",names[target],verb],YES);
    return YES;
}
