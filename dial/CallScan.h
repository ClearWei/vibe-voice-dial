static id startControl,startWindow,agStartControl,agStartWindow;
static id liveWindow,liveStop,liveMic,grokMenu,skyButton;
static NSArray *liveButtons,*liveChecks;
static BOOL codexInAgentTabOnly=NO;

static NSArray *codexStartLabels(void){
    return @[@"开启语音聊天",@"开启新的语音聊天",@"开始新的语音聊天",@"Start new voice chat",
             @"开始语音聊天",@"Start voice chat",@"開啟語音聊天",@"開啟新的語音聊天",
             @"使用语音模式",@"Use voice mode",@"Start voice",@"开始语音",@"开启语音"];
}
static NSArray *codexStopLabels(void){
    return @[@"停止语音聊天",@"Stop voice chat",@"结束语音聊天",@"End voice chat",
             @"关闭语音聊天",@"關閉語音聊天"];
}
static NSArray *agStartLabels(void){
    return @[@"Start Voice mode",@"Start voice mode",
             @"启动语音模式",@"开启语音模式",@"开始语音模式",@"进入语音模式",
             @"啟動語音模式",@"開啟語音模式",@"開始語音模式"];
}
static NSArray *agStopLabels(void){
    return @[@"End Voice mode",@"End voice mode",
             @"结束语音模式",@"退出语音模式",@"关闭语音模式",@"停止语音模式",
             @"結束語音模式",@"退出語音模式"];
}
static NSArray *muteLabels(BOOL muted,Call c){
    NSArray *labels=muted?@[@"取消麦克风静音",@"取消静音麦克风",@"将麦克风取消静音",@"解除麦克风静音",@"打开麦克风",@"开启麦克风",@"取消麥克風靜音",@"Unmute microphone",@"Unmute mic"]:
        @[@"将麦克风静音",@"静音麦克风",@"关闭麦克风",@"將麥克風靜音",@"Mute microphone",@"Mute mic"];
    if(c==Jarvis||c==Skydive)return [labels arrayByAddingObject:muted?@"Unmute":@"Mute"];
    // Muse and Grok expose short labels during an active voice call.
    return (c==Muse||c==Grok)?[labels arrayByAddingObjectsFromArray:muted?@[@"取消静音",@"Unmute",@"解除静音"]:@[@"静音",@"Mute"]]:labels;
}
static int micState(id control){
    if(!control)return -1;
    BOOL mute=NO,restore=NO;
    for(NSString *label in muteLabels(NO,Muse))mute|=named(control,label);
    for(NSString *label in muteLabels(YES,Muse))restore|=named(control,label);
    if(named(control,@"Mute"))mute=YES;
    if(named(control,@"Unmute"))restore=YES;
    if(mute==restore)return -1;
    if(restore)return 1;
    // Toggle buttons (AXCheckBox) in Electron/Web may keep "Mute mic" and flip AXValue to 1 when muted.
    if([ax(control,@"AXRole") isEqual:@"AXCheckBox"]){
        id val=ax(control,@"AXValue");
        if([val isKindOfClass:NSNumber.class])return [val intValue]?1:0;
    }
    return 0;
}
static BOOL codexWindow(id w,NSArray *b){
    // Accept both "ChatGPT" and "Codex" window titles across OpenAI ChatGPT & Codex builds,
    // excluding Jarvis / Skydive companion panels.
    return !named(w,@"Jarvis") && !named(w,@"Skydive") && !named(w,@"Skydive Launcher") &&
        !has(b,@"Call Jarvis") && !has(b,@"Open Jarvis in Codex") && !has(b,@"Open Jarvis in ChatGPT");
}
static BOOL isPreferredWindow(id w){
    return [ax(w,@"AXMain") isEqual:@YES] || [ax(w,@"AXFocused") isEqual:@YES];
}
static id unique(NSArray *elements,NSArray *labels){
    id match=nil;
    for(id e in elements)for(NSString *label in labels)if(named(e,label)){
        if(match)return nil;
        match=e;break;
    }
    return match;
}
static id firstEnabledMatch(NSArray *elements,NSArray *labels){
    id u=unique(elements,labels);
    if(u&&[ax(u,@"AXEnabled") isEqual:@YES])return u;
    for(id e in elements){
        if(![ax(e,@"AXEnabled") isEqual:@YES])continue;
        for(NSString *label in labels)if(named(e,label))return e;
    }
    return u;
}
static id lastEnabledMatch(NSArray *elements,NSArray *labels){
    id u=unique(elements,labels);
    if(u&&[ax(u,@"AXEnabled") isEqual:@YES])return u;
    id found=nil;
    for(id e in elements){
        if(![ax(e,@"AXEnabled") isEqual:@YES])continue;
        for(NSString *label in labels)if(named(e,label)){found=e;break;}
    }
    return found?:u;
}
#import "MuseLabels.h"
static BOOL checkingMuseOffer,antigravityDenied;
static Call scanCalls(void){
    deniedApp=nil;readFailed=NO;antigravityDenied=NO;codexInAgentTabOnly=NO;
    startControl=startWindow=agStartControl=agStartWindow=nil;
    liveWindow=liveStop=liveMic=grokMenu=skyButton=nil;
    liveButtons=liveChecks=nil;
    if(!AXIsProcessTrusted())return Unknown;
    Call result=Idle;
    BOOL sawCodexWin=NO;
    for(NSString *name in @[@"ChatGPT",@"Muse",@"Grok",@"Jarvis",@"Skydive",@"Antigravity"]){
        sourceApp=name;
        NSArray *procs=matchingProcesses(name);
        if(!procs.count)continue;
        BOOL agApp=[name isEqual:@"Antigravity"];
        BOOL sky=[name isEqual:@"Skydive"];
        for(id process in procs){
            readFailed=NO;
            NSArray *wins=ax(process,@"AXWindows");
            if(!wins){
                if(agApp&&[deniedApp isEqual:@"Antigravity"]){
                    antigravityDenied=YES;deniedApp=nil;readFailed=NO;
                }
                readFailed=NO;
                continue;
            }
            if(sky){
                id bar=ax(process,@"AXMenuBar");
                int launchers=0,voiceEnds=0,directEnds=0;
                BOOL startVoice=NO,otherStop=NO;
                id voiceEnd=nil,skyWin=nil;
                for(id entry in items(bar,@"AXMenuItem")){
                    BOOL start=named(entry,@"Start Voice"),stop=named(entry,@"Stop Voice");
                    if(!start&&!stop&&!named(entry,@"Stop Skydive")&&!named(entry,@"Stop Skydive and Hide Composer"))continue;
                    id enabled=ax(entry,@"AXEnabled");
                    if(![enabled isKindOfClass:NSNumber.class]||![enabled boolValue])continue;
                    if(start)startVoice=YES;
                    else if(stop){voiceEnds++;voiceEnd=entry;}
                    else otherStop=YES;
                }
                for(id w in wins)if(named(w,@"Skydive Launcher")){
                    launchers++;skyWin=w;
                    for(id b in buttons(w))if(named(b,@"Stop Skydive")&&[ax(b,@"AXEnabled") isEqual:@YES]&&[ax(b,@"AXWindow") isEqual:w]){
                        directEnds++;skyButton=b;
                    }
                }
                Call activity=skyVoiceState(launchers,voiceEnds,directEnds,startVoice,otherStop,
                    bar!=nil&&ax(bar,@"AXChildren")!=nil);
                if(activity==Unknown&&launchers==1&&directEnds==1)activity=Skydive;
                if(activity==Skydive){
                    if(result!=Idle)return Unknown;
                    result=Skydive;liveWindow=skyWin;liveStop=voiceEnd?:skyButton;
                }
            }
            for(id w in wins){
                if(named(w,@"Skydive Launcher"))continue;
                if(![ax(w,@"AXRole") isEqual:@"AXWindow"]||!ax(w,@"AXChildren"))continue;
                NSMutableArray *b=[NSMutableArray array],*chk=[NSMutableArray array];
                collectTwo(w,@"AXButton",@"AXCheckBox",b,chk,0);
                if([name isEqual:@"Muse"]){
                    if(!checkingMuseOffer&&has(b,@"发起通话"))return Unknown;
                    int ends=0,mics=0;
                    id end=nil,mic=nil;
                    for(id e in b){
                        id ident=ax(e,@"AXIdentifier");
                        if([ident isEqual:@"voice-call-end-control"]){ends++;end=e;}
                        if([ident isEqual:@"voice-call-microphone-control"]){mics++;mic=e;}
                    }
                    if(ends||mics||[ax(w,@"AXIdentifier") isEqual:@"VoiceCallPictureInPicture"]){
                        if(result!=Idle||ends!=1||mics>1||![ax(end,@"AXWindow") isEqual:w]||
                           !museEndLabel(end)||(mic&&![ax(mic,@"AXWindow") isEqual:w]))continue;
                        result=Muse;liveWindow=w;liveStop=end;liveMic=mic;
                        continue;
                    }
                    // Ignore Muse's mirrored "结束语音通话" button inside the main hatch-full window.
                    if([[ax(w,@"AXIdentifier") description] isEqualToString:@"hatch-full"])continue;
                }
                if([name isEqual:@"Grok"]&&named(w,@"Grok Bot Point and Chat"))continue;
                BOOL codex=[name isEqual:@"ChatGPT"]&&codexWindow(w,b);
                if(codex){
                    sawCodexWin=YES;
                    id cand=lastEnabledMatch(b,codexStartLabels());
                    if(cand&&(!startControl||isPreferredWindow(w))){
                        startControl=cand;startWindow=w;
                    }
                }
                if(agApp){
                    id cand=firstEnabledMatch(b,agStartLabels());
                    if(cand&&(!agStartControl||isPreferredWindow(w))){
                        agStartControl=cand;agStartWindow=w;
                    }
                }
                NSArray *baseEndLabels=@[@"停止语音聊天",@"Stop voice chat",@"结束语音聊天",@"End voice chat",
                                         @"关闭语音聊天",@"關閉語音聊天",
                                         @"结束通话",@"取消语音通话",@"挂断",@"Hang up",@"End call",@"Cancel call",@"结束语音通话"];
                NSArray *labels=[baseEndLabels arrayByAddingObjectsFromArray:agStopLabels()];
                id end=agApp?firstEnabledMatch(b,agStopLabels()):(codex?lastEnabledMatch(b,codexStopLabels()):unique(b,labels));
                if(!end)continue;
                if(sky&&result==Skydive&&[w isEqual:liveWindow])continue;
                Call matchedCall=Idle;
                if(codex&&lastEnabledMatch(@[end],codexStopLabels()))matchedCall=Codex;
                else if([name isEqual:@"Grok"]&&(named(end,@"挂断")||named(end,@"Hang up")))matchedCall=Grok;
                else if([name isEqual:@"Jarvis"]&&(has(b,@"Open Jarvis in Codex")||has(b,@"Open Jarvis in ChatGPT"))&&(named(end,@"End call")||named(end,@"Cancel call")))matchedCall=Jarvis;
                else if(agApp&&firstEnabledMatch(@[end],agStopLabels()))matchedCall=Antigravity;
                if(matchedCall>=Codex){
                    if(result!=Idle&&result!=matchedCall)return Unknown;
                    result=matchedCall;
                    liveWindow=w;liveStop=end;liveButtons=b;liveChecks=chk;
                }
            }
            if([name isEqual:@"Grok"]&&result==Grok){
                NSArray *menu=items(ax(process,@"AXExtrasMenuBar"),@"AXMenuItem");
                grokMenu=unique(menu,@[@"结束语音聊天",@"End Voice Chat"]);
            }
        }
    }
    if(sawCodexWin&&!startControl&&result==Idle)codexInAgentTabOnly=YES;
    if(result==Muse){
        sourceApp=@"Muse";
        if(micState(liveMic)<0)liveMic=nil;
    }else if(result>=Codex){
        sourceApp=names[result];
        NSArray *controls=(liveButtons&&liveChecks)?[liveButtons arrayByAddingObjectsFromArray:liveChecks]:
            [buttons(liveWindow) arrayByAddingObjectsFromArray:items(liveWindow,@"AXCheckBox")];
        NSArray *labels=[muteLabels(NO,result) arrayByAddingObjectsFromArray:muteLabels(YES,result)];
        NSArray *allMicLabels=[labels arrayByAddingObject:@"麦克风静音"];
        liveMic=(result==Antigravity)?firstEnabledMatch(controls,allMicLabels):
                (result==Codex)?lastEnabledMatch(controls,allMicLabels):unique(controls,allMicLabels);
        if([liveMic isEqual:liveStop]||micState(liveMic)<0)liveMic=nil;
    }
    if(result!=Idle){startControl=startWindow=nil;agStartControl=agStartWindow=nil;}
    readFailed=NO;
    return result;
}
static Call probe(void){
    snapshotLabels=[NSMapTable strongToStrongObjectsMapTable];
    Call seen=scanCalls();
    snapshotLabels=nil;
    return seen;
}
