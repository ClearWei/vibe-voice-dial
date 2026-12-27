// Only the two helper failures before Call Jarvis may enter this path.
// Never infer failure from silence or from a delayed connection.
static id jarvisChat(void){
    BOOL ambiguous=NO;
    id process=app(@"ChatGPT",&ambiguous),match=nil;
    if(ambiguous||!process)return nil;
    for(id w in ax(process,@"AXWindows"))if([ax(w,@"AXTitle") isEqual:@"Jarvis"]){
        if(match||![ax(w,@"AXRole") isEqual:@"AXWindow"])return nil;
        match=w;
    }
    return match;
}
static id jarvisChatCallButton(id window){
    if(!window)return nil;
    NSArray *controls=[buttons(window) arrayByAddingObjectsFromArray:items(window,@"AXCheckBox")];
    id btn=unique(controls,@[@"发起通话",@"Call Jarvis",@"开始通话"]);
    if(!btn||![ax(btn,@"AXWindow") isEqual:window]||![ax(btn,@"AXEnabled") isEqual:@YES])return nil;
    return btn;
}
static BOOL isJarvisDotText(id val){
    if(![val isKindOfClass:NSString.class])return NO;
    NSString *s=(NSString *)val;
    return [s isEqualToString:@"Dot"]||[s hasPrefix:@"Dot,"]||[s hasPrefix:@"Dot，"]||[s hasPrefix:@"Dot "];
}
static id jarvisDot(id spot){
    NSArray *entries=items(ax(spot,@"AXExtrasMenuBar"),@"AXMenuBarItem");
    id match=nil;
    for(id e in entries){
        id desc=ax(e,@"AXDescription"),title=ax(e,@"AXTitle");
        if((isJarvisDotText(desc)||isJarvisDotText(title))&&[ax(e,@"AXEnabled") isEqual:@YES]){
            if(match)return nil;
            match=e;
        }
    }
    return match;
}
static NSArray *jarvisControls(id window){
    NSArray *b=buttons(window);
    id anchor=unique(b,@[@"Open Jarvis in Codex",@"Open Jarvis in ChatGPT"]);
    id call=unique(b,@[@"Call Jarvis"]);
    if(!anchor||!call||[anchor isEqual:call]||has(b,@"End call")||has(b,@"Cancel call")||
       ![ax(anchor,@"AXWindow") isEqual:window]||![ax(call,@"AXWindow") isEqual:window]||
       ![ax(call,@"AXEnabled") isEqual:@YES])return nil;
    for(NSString *key in @[@"AXTitle",@"AXDescription"]){
        id label=ax(call,key);
        if(label&&![label isEqual:@""]&&![label isEqual:@"Call Jarvis"])return nil;
    }
    return @[anchor,call];
}
static void recoverJarvisPanel(NSDictionary *data){
    [watch invalidate];
    NSUUID *ticket=requestID;
    double deadline=MIN(now()+4,state.retryAfter);
    NSString *ending=[data[@"line"] hasSuffix:@" Jarvis start no-panel\n"]?
        @" Jarvis start no-panel\n":@" Jarvis start no-jarvis-control\n";
    readFailed=NO;
    id chat=jarvisChat();
    if(!chat||readFailed){clearSession();display(@"未能核对 Jarvis 聊天，未拨号");return;}
    // Prefer the direct "发起通话" toggle inside ChatGPT's Jarvis window when present.
    id directBtn=jarvisChatCallButton(chat);
    if(directBtn&&!readFailed&&probe()==Idle){
        BOOL sent=AXUIElementPerformAction((__bridge AXUIElementRef)directBtn,kAXPressAction)==kAXErrorSuccess;
        clearSession();guardUntil=now()+1;
        display(sent?@"Jarvis · 已按发起通话，请查看连接状态":@"Jarvis 发起通话键未响应，请查看窗口");
        return;
    }
    __block id spot=nil,panelWindow=nil;
    __block BOOL opened=NO;
    BOOL (^pending)(NSTimer *)=^BOOL(NSTimer *timer){
        return watch==timer&&ticket&&ticket==requestID&&target==Jarvis&&!ready&&
            !state.visible&&state.selected==Jarvis&&now()<deadline&&AXIsProcessTrusted()&&
            [data isEqual:receipt()]&&freshReceipt(data[@"line"],ending,![data isEqual:baseline],
                began,[data[@"time"] timeIntervalSinceReferenceDate],wall());
    };
    display(@"正在核对 Jarvis 通话面板");
    watch=[NSTimer scheduledTimerWithTimeInterval:.2 repeats:YES block:^(NSTimer *timer){
        if(timer!=watch)return;
        readFailed=NO;
        BOOL ambiguous=NO;
        id process=app(@"Jarvis",&ambiguous);
        if(!pending(timer)||ambiguous||(spot&&![spot isEqual:process])||
           ![chat isEqual:jarvisChat()]||readFailed){
            clearSession();display(@"未能核对 Jarvis 面板，未拨号");return;
        }
        if(!process)return;
        spot=process;
        NSArray *wins=ax(spot,@"AXWindows");
        if(!wins||wins.count>1||(panelWindow&&![panelWindow isEqual:wins.firstObject])||readFailed){
            clearSession();display(@"Jarvis 面板已变化，未拨号");return;
        }
        if(!wins.count&&opened)return;
        if(wins.count)panelWindow=wins.firstObject;
        id candidate=panelWindow?jarvisControls(panelWindow):jarvisDot(spot);
        if(!candidate||readFailed)return;
        if(probe()!=Idle||![chat isEqual:jarvisChat()]||![wins isEqual:ax(spot,@"AXWindows")]||
           ![candidate isEqual:(panelWindow?jarvisControls(panelWindow):jarvisDot(spot))]||
           readFailed||!pending(timer)){
            clearSession();display(@"通话状态或 Jarvis 目标已变化，未拨号");return;
        }
        if(!panelWindow){
            opened=YES;
            if(AXUIElementPerformAction((__bridge AXUIElementRef)candidate,kAXPressAction)!=kAXErrorSuccess){
                clearSession();display(@"未能打开 Jarvis 面板");
            }
            return;
        }
        [timer invalidate];
        id button=[candidate lastObject];
        BOOL sent=AXUIElementPerformAction((__bridge AXUIElementRef)button,kAXPressAction)==kAXErrorSuccess;
        clearSession();guardUntil=now()+1;
        display(sent?@"Jarvis · 已按呼叫键，请查看连接状态":@"Jarvis 呼叫键未响应，请查看面板");
    }];
}
