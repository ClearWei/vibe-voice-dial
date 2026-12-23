static id startControl,startWindow,agStartControl,agStartWindow;
static id liveWindow,liveStop,liveMic,grokMenu,skyButton;
static NSArray *liveButtons,*liveChecks;
static NSArray *muteLabels(BOOL muted,Call c){
    NSArray *labels=muted?@[@"取消麦克风静音",@"取消静音麦克风",@"将麦克风取消静音",@"打开麦克风",@"开启麦克风",@"Unmute microphone",@"Unmute mic"]:
        @[@"将麦克风静音",@"静音麦克风",@"关闭麦克风",@"Mute microphone",@"Mute mic"];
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
    // A generic voice button also appears in other chats.
    return [ax(w,@"AXTitle") isEqual:@"Codex"] && !named(w,@"Jarvis") && !named(w,@"Skydive") &&
        !has(b,@"Call Jarvis")&&!has(b,@"Open Jarvis in Codex")&&!has(b,@"Open Jarvis in ChatGPT");
}
static id unique(NSArray *elements,NSArray *labels){
    id match=nil;
    for(id e in elements)for(NSString *label in labels)if(named(e,label)){
        if(match)return nil;
        match=e;break;
    }
    return match;
}
#import "MuseLabels.h"
static BOOL checkingMuseOffer,antigravityDenied;
static Call scanCalls(void){
    deniedApp=nil;readFailed=NO;antigravityDenied=NO;
    startControl=startWindow=agStartControl=agStartWindow=nil;
    liveWindow=liveStop=liveMic=grokMenu=skyButton=nil;
    liveButtons=liveChecks=nil;
    if(!AXIsProcessTrusted())return Unknown;
    Call result=Idle;
    int starts=0,agStarts=0;
    for(NSString *name in @[@"ChatGPT",@"Muse",@"Grok",@"Jarvis",@"Skydive",@"Antigravity"]){
        sourceApp=name;
        BOOL ambiguous=NO;
        id process=app(name,&ambiguous);
        if(ambiguous)return Unknown;
        if(!process)continue;
        BOOL agApp=[name isEqual:@"Antigravity"];
        NSArray *wins=ax(process,@"AXWindows");
        if(!wins){
            if(agApp&&[deniedApp isEqual:@"Antigravity"]){
                antigravityDenied=YES;deniedApp=nil;readFailed=NO;continue;
            }
            return Unknown;
        }
        BOOL sky=[name isEqual:@"Skydive"];
        BOOL museMirror=NO;
        if(sky){
            id bar=ax(process,@"AXMenuBar");
            int launchers=0,voiceEnds=0,directEnds=0;
            BOOL startVoice=NO,otherStop=NO;
            id voiceEnd=nil,skyWindow=nil;
            for(id entry in items(bar,@"AXMenuItem")){
                BOOL start=named(entry,@"Start Voice"),stop=named(entry,@"Stop Voice");
                if(!start&&!stop&&!named(entry,@"Stop Skydive")&&!named(entry,@"Stop Skydive and Hide Composer"))continue;
                id enabled=ax(entry,@"AXEnabled");
                if(![enabled isKindOfClass:NSNumber.class])return Unknown;
                if(![enabled boolValue])continue;
                if(start)startVoice=YES;
                else if(stop){voiceEnds++;voiceEnd=entry;}
                else otherStop=YES;
            }
            for(id w in wins)if(named(w,@"Skydive Launcher")){
                launchers++;skyWindow=w;
                for(id b in buttons(w))if(named(b,@"Stop Skydive")&&[ax(b,@"AXEnabled") isEqual:@YES]&&[ax(b,@"AXWindow") isEqual:w]){
                    directEnds++;skyButton=b;
                }
            }
            Call activity=skyVoiceState(launchers,voiceEnds,directEnds,startVoice,otherStop,
                bar!=nil&&ax(bar,@"AXChildren")!=nil&&!readFailed);
            if(activity==Unknown&&launchers==1&&directEnds==1&&!readFailed){
                // Skydive Launcher is visible on screen with an enabled Stop Skydive button.
                activity=Skydive;
            }
            if(activity==Unknown)return Unknown;
            if(activity==Skydive){
                if(result!=Idle)return Unknown;
                result=Skydive;liveWindow=skyWindow;liveStop=voiceEnd?:skyButton;
            }
        }
        for(id w in wins){
            BOOL launcher=named(w,@"Skydive Launcher");
            if(launcher&&!sky)return Unknown;
            if(![ax(w,@"AXRole") isEqual:@"AXWindow"]||!ax(w,@"AXChildren"))return Unknown;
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
                       !museEndLabel(end)||(mic&&![ax(mic,@"AXWindow") isEqual:w]))return Unknown;
                    for(id e in b)if(![e isEqual:end])for(NSString *label in museEndNames())
                        if(named(e,label))return Unknown;
                    if(!mics&&!unique(@[end],museEndNames()))return Unknown;
                    result=Muse;liveWindow=w;liveStop=end;liveMic=mic;
                    continue;
                }
                // Muse mirrors the floating call's end command in the main
                // hatch-full chat. It is never a control target of its own.
                BOOL mirrorHere=NO;
                for(id e in b)for(NSString *label in museEndNames())if(named(e,label)){
                    if(museMirror||![label isEqual:@"结束语音通话"]||
                       ![ax(w,@"AXIdentifier") isEqual:@"hatch-full"]||
                       ![ax(w,@"AXTitle") isEqual:@"Muse"]||![ax(e,@"AXWindow") isEqual:w]||
                       ![ax(e,@"AXTitle") isEqual:label]||[ax(e,@"AXDescription") length]||
                       [ax(e,@"AXIdentifier") length])return Unknown;
                    museMirror=mirrorHere=YES;
                }
                if(mirrorHere)continue;
            }
            if([name isEqual:@"Grok"]&&named(w,@"Grok Bot Point and Chat"))return Unknown;
            BOOL codex=[name isEqual:@"ChatGPT"]&&codexWindow(w,b);
            if(codex){
                for(id button in b)if(named(button,@"开始新的语音聊天")||named(button,@"Start new voice chat")){
                    startControl=button;startWindow=w;starts++;
                }
            }
            BOOL ag=[name isEqual:@"Antigravity"];
            if(ag){
                for(id button in b)if(named(button,@"Start Voice mode")||named(button,@"开始语音模式")){
                    agStartControl=button;agStartWindow=w;agStarts++;
                }
            }
            NSArray *labels=@[@"停止语音聊天",@"Stop voice chat",@"结束通话",@"取消语音通话",@"挂断",@"Hang up",@"End call",@"Cancel call",@"结束语音通话",@"End Voice mode"];
            id end=unique(b,labels);
            if(!end){for(NSString *label in labels)if(has(b,label))return Unknown;continue;}
            if(sky&&result==Skydive&&[w isEqual:liveWindow]&&(named(end,@"Stop voice chat")||named(end,@"停止语音聊天")))continue;
            if(result!=Idle)return Unknown;
            if(codex&&(named(end,@"停止语音聊天")||named(end,@"Stop voice chat")))result=Codex;
            else if([name isEqual:@"Grok"]&&named(w,@"Grok Bot")&&(named(end,@"挂断")||named(end,@"Hang up")))result=Grok;
            else if([name isEqual:@"Jarvis"]&&(has(b,@"Open Jarvis in Codex")||has(b,@"Open Jarvis in ChatGPT"))&&(named(end,@"End call")||named(end,@"Cancel call")))result=Jarvis;
            else if(ag&&named(end,@"End Voice mode"))result=Antigravity;
            else return Unknown;
            liveWindow=w;liveStop=end;liveButtons=b;liveChecks=chk;
        }
        if(museMirror){
            id panelID=ax(liveWindow,@"AXIdentifier");
            if(result!=Muse||!liveMic||(![panelID isEqual:@"VoiceCallPictureInPicture"]&&
                ![panelID isEqual:@"AmbientPanel"]))return Unknown;
        }
        if([name isEqual:@"Grok"]){
            NSArray *menu=items(ax(process,@"AXExtrasMenuBar"),@"AXMenuItem");
            if(has(menu,@"结束语音聊天")||has(menu,@"End Voice Chat")){
                grokMenu=unique(menu,@[@"结束语音聊天",@"End Voice Chat"]);
                if(result!=Grok||!grokMenu)return Unknown;
            }
        }
    }
    if(result==Muse){
        sourceApp=@"Muse";
        if(micState(liveMic)<0)liveMic=nil;
    }else if(result>=Codex){
        sourceApp=names[result];
        NSArray *controls=(liveButtons&&liveChecks)?[liveButtons arrayByAddingObjectsFromArray:liveChecks]:
            [buttons(liveWindow) arrayByAddingObjectsFromArray:items(liveWindow,@"AXCheckBox")];
        NSArray *labels=[muteLabels(NO,result) arrayByAddingObjectsFromArray:muteLabels(YES,result)];
        liveMic=unique(controls,[labels arrayByAddingObject:@"麦克风静音"]);
        if([liveMic isEqual:liveStop]||micState(liveMic)<0)liveMic=nil;
    }
    if(readFailed)return Unknown;
    if(starts!=1||result!=Idle)startControl=startWindow=nil;
    if(agStarts!=1||result!=Idle)agStartControl=agStartWindow=nil;
    return result;
}
static Call probe(void){
    snapshotLabels=[NSMapTable strongToStrongObjectsMapTable];
    Call seen=scanCalls();
    snapshotLabels=nil;
    return seen;
}
