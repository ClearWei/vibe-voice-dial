// Feed synthetic accessibility trees to the production scanCalls()/probe().
// No AppKit, AX, launchers, files, real processes or event dispatch.
#import <Foundation/Foundation.h>
#import "../dial/State.h"
#include <stdio.h>

typedef NSMutableDictionary<NSString *,id> Node;
static BOOL readFailed,diagnose,trusted;
static NSString *sourceApp,*deniedApp,*duplicate;
static NSMapTable *snapshotLabels;
static NSArray *names,*processNames;
static NSMutableDictionary *processes,*windowsByNode;
static Node *denied,*window,*stop,*mic,*menuEnd,*directEnd;
static NSUInteger serial,checks,failures;

static BOOL AXIsProcessTrusted(void){return trusted;}
static id app(NSString *name,BOOL *ambiguous){
    *ambiguous=[name isEqual:duplicate];
    return *ambiguous?nil:processes[name];
}
static id ax(id e,NSString *key){
    if(!e)return nil;
    if(e==denied){deniedApp=sourceApp;readFailed=YES;return nil;}
    if([key isEqual:@"AXWindow"])return windowsByNode[e[@"id"]];
    return e[key];
}
static BOOL named(id e,NSString *label){
    if(!e)return NO;
    NSArray *pair=[snapshotLabels objectForKey:e];
    if(!pair){
        pair=@[ax(e,@"AXTitle")?:@"",ax(e,@"AXDescription")?:@""];
        [snapshotLabels setObject:pair forKey:e];
    }
    return [pair containsObject:label];
}
static void collect(id e,NSString *role,NSMutableArray *out,int depth){
    if(!e)return;
    if(depth>48){readFailed=YES;return;}
    NSString *r=ax(e,@"AXRole");
    if([r isEqual:role]){[out addObject:e];return;}
    if([@[@"AXStaticText",@"AXTextField",@"AXTextArea",@"AXImage"] containsObject:r?:@""])return;
    for(id child in ax(e,@"AXChildren"))collect(child,role,out,depth+1);
}
static NSArray *items(id e,NSString *role){
    NSMutableArray *out=[NSMutableArray array];
    collect(e,role,out,0);return out;
}
static NSArray *buttons(id w){return items(w,@"AXButton");}
static BOOL has(NSArray *elements,NSString *label){
    for(id e in elements)if(named(e,label))return YES;
    return NO;
}
#import "../dial/CallScan.h"

static Node *node(NSString *role,NSString *label,id owner){
    Node *n=[@{@"id":@(++serial),@"AXRole":role,@"AXEnabled":@YES,@"AXChildren":@[]} mutableCopy];
    if(label)n[@"AXTitle"]=label;
    if(owner)windowsByNode[n[@"id"]]=owner; // external back links avoid tree cycles
    return n;
}
static Node *addProcess(Call c){
    Node *p=node(@"AXApplication",processNames[c],nil);
    p[@"AXWindows"]=@[];
    p[@"AXMenuBar"]=node(@"AXMenuBar",nil,nil);
    p[@"AXExtrasMenuBar"]=node(@"AXMenuBar",nil,nil);
    processes[processNames[c]]=p;
    return p;
}
static void reset(void){
    trusted=YES;diagnose=NO;checkingMuseOffer=NO;duplicate=nil;
    denied=window=stop=mic=menuEnd=directEnd=nil;
    processes=[NSMutableDictionary dictionary];windowsByNode=[NSMutableDictionary dictionary];
}
static void addCall(Call c){
    Node *p=addProcess(c);
    NSString *title=@[@"Codex",@"Jarvis",@"Skydive Launcher",@"Grok Bot",@""][c];
    window=node(@"AXWindow",title,nil);
    p[@"AXWindows"]=@[window];p[@"AXFocusedWindow"]=window;
    stop=node(@"AXButton",@[@"Stop voice chat",@"End call",@"Stop Skydive",@"挂断",@"结束通话"][c],window);
    mic=node(@"AXButton",@[@"Mute microphone",@"Mute",@"Mute",@"Mute mic",@"静音"][c],window);
    Node *group=node(@"AXGroup",nil,window);
    group[@"AXChildren"]=@[mic,stop];window[@"AXChildren"]=@[group];
    if(c==Muse){
        // Muse exposes Chinese descriptions, an untitled PiP and a separate chat.
        window[@"AXIdentifier"]=@"VoiceCallPictureInPicture";
        stop[@"AXIdentifier"]=@"voice-call-end-control";
        mic[@"AXIdentifier"]=@"voice-call-microphone-control";
        for(Node *e in @[stop,mic]){e[@"AXDescription"]=e[@"AXTitle"];[e removeObjectForKey:@"AXTitle"];}
        Node *chat=node(@"AXWindow",@"Muse",nil);chat[@"AXIdentifier"]=@"hatch-full";
        p[@"AXWindows"]=@[window,chat];
    }else if(c==Jarvis){
        group[@"AXChildren"]=@[node(@"AXButton",@"Open Jarvis in ChatGPT",window),mic,stop];
    }else if(c==Skydive){
        directEnd=stop;stop=node(@"AXMenuItem",@"Stop Voice",nil);
        Node *start=node(@"AXMenuItem",@"Start Voice",nil);start[@"AXEnabled"]=@NO;
        p[@"AXMenuBar"][@"AXChildren"]=@[start,stop];
    }else if(c==Grok){
        menuEnd=node(@"AXMenuItem",@"End Voice Chat",nil);
        p[@"AXExtrasMenuBar"][@"AXChildren"]=@[menuEnd];
    }
}
static void expect(BOOL condition,const char *scenario,int line){
    checks++;
    if(!condition){failures++;fprintf(stderr,"CallScanTests.m:%d failed: %s\n",line,scenario);}
}
#define CHECK(...) expect((__VA_ARGS__),#__VA_ARGS__,__LINE__)

int main(void){@autoreleasepool{
    names=@[@"Codex",@"Jarvis",@"Skydive",@"Grok Bot",@"Muse"];
    processNames=@[@"ChatGPT",@"Jarvis",@"Skydive",@"Grok",@"Muse"];
    reset();CHECK(probe()==Idle&&!liveStop&&!liveMic&&!snapshotLabels);
    for(Call c=Codex;c<TargetCount;c++)addProcess(c);
    Node *start=node(@"AXMenuItem",@"Start Voice",nil);
    Node *off=node(@"AXMenuItem",@"Stop Skydive",nil);off[@"AXEnabled"]=@NO;
    processes[@"Skydive"][@"AXMenuBar"][@"AXChildren"]=@[start,off];
    CHECK(probe()==Idle);
    trusted=NO;CHECK(probe()==Unknown);
    for(Call c=Codex;c<TargetCount;c++){
        reset();addCall(c);
        CHECK(probe()==c&&liveWindow==window&&liveStop==stop&&liveMic==mic&&micState(liveMic)==0);
        CHECK(grokMenu==menuEnd&&skyButton==directEnd&&!snapshotLabels);
        if(c==Muse)mic[@"AXDescription"]=@"取消静音";
        else mic[@"AXTitle"]=(c==Jarvis||c==Skydive)?@"Unmute":@"Unmute microphone";
        CHECK(probe()==c&&micState(liveMic)==1); // labels must not survive a snapshot
        [processes removeAllObjects];CHECK(probe()==Idle&&!liveWindow&&!liveStop&&!liveMic&&!skyButton&&!grokMenu);
        reset();duplicate=processNames[c];CHECK(probe()==Unknown);
        reset();denied=addProcess(c);CHECK(probe()==Unknown&&readFailed&&[deniedApp isEqual:processNames[c]]);
        reset();[addProcess(c) removeObjectForKey:@"AXWindows"];CHECK(probe()==Unknown);
        reset();addCall(c);[window removeObjectForKey:@"AXChildren"];CHECK(probe()==Unknown);
        for(Call other=c+1;other<TargetCount;other++){
            reset();addCall(c);addCall(other);CHECK(probe()==Unknown);
        }
    }
    reset();addCall(Muse);window[@"AXIdentifier"]=@"AmbientPanel";window[@"AXTitle"]=@"AmbientPanel";
    CHECK(probe()==Muse&&liveStop==stop&&liveMic==mic);
    stop[@"AXDescription"]=@"取消语音通话";CHECK(probe()==Muse);
    stop[@"AXDescription"]=@"结束语音通话";CHECK(probe()==Muse);
    stop[@"AXDescription"]=@"End voice call";mic[@"AXDescription"]=@"Unmute";
    CHECK(probe()==Muse&&micState(liveMic)==1);
    [stop removeObjectForKey:@"AXDescription"];CHECK(probe()==Muse&&liveStop==stop);
    stop[@"AXDescription"]=@"Delete";CHECK(probe()==Unknown);
    stop[@"AXDescription"]=@"结束通话";
    mic[@"AXIdentifier"]=@"unrelated";CHECK(probe()==Muse&&!liveMic);
    stop[@"AXIdentifier"]=@"wrong-end";CHECK(probe()==Unknown);
    reset();addCall(Muse);window[@"AXChildren"]=@[];CHECK(probe()==Unknown);
    reset();addCall(Muse);window[@"AXChildren"]=@[mic];CHECK(probe()==Unknown);
    reset();addCall(Muse);window[@"AXChildren"]=@[stop,mic,mic];CHECK(probe()==Unknown);
    reset();addCall(Muse);[windowsByNode removeObjectForKey:stop[@"id"]];CHECK(probe()==Unknown);
    reset();addCall(Muse);windowsByNode[mic[@"id"]]=node(@"AXWindow",@"other",nil);CHECK(probe()==Unknown);
    reset();addCall(Muse);
    window[@"AXChildren"]=@[node(@"AXButton",@"发起通话",window),node(@"AXButton",@"取消",window)];
    CHECK(probe()==Unknown);
    reset();addCall(Muse);window[@"AXChildren"]=@[stop,mic,node(@"AXButton",@"结束通话",window)];
    CHECK(probe()==Unknown);
    for(NSString *name in museEndNames()){
        reset();addCall(Muse);window[@"AXChildren"]=@[stop,mic,node(@"AXButton",name,window)];
        CHECK(probe()==Unknown);
    }
    reset();addCall(Muse);
    Node *mainChat=processes[@"Muse"][@"AXWindows"][1];
    Node *mirror=node(@"AXButton",@"结束语音通话",mainChat);
    mainChat[@"AXChildren"]=@[mirror];
    CHECK(probe()==Muse&&liveStop==stop&&liveMic==mic);
    processes[@"Muse"][@"AXWindows"]=@[mainChat,window];
    window[@"AXIdentifier"]=@"AmbientPanel";
    CHECK(probe()==Muse&&liveStop==stop&&liveMic==mic);
    mainChat[@"AXChildren"]=@[mirror,mirror];CHECK(probe()==Unknown);
    mainChat[@"AXChildren"]=@[mirror];mainChat[@"AXIdentifier"]=@"other";CHECK(probe()==Unknown);
    mainChat[@"AXIdentifier"]=@"hatch-full";mirror[@"AXTitle"]=@"End call";CHECK(probe()==Unknown);
    mirror[@"AXTitle"]=@"结束语音通话";processes[@"Muse"][@"AXWindows"]=@[mainChat];CHECK(probe()==Unknown);
    processes[@"Muse"][@"AXWindows"]=@[mainChat,window];addCall(Skydive);CHECK(probe()==Unknown);
    reset();addCall(Skydive);stop[@"AXEnabled"]=@NO;CHECK(probe()==Unknown);
    reset();addCall(Skydive);stop[@"AXTitle"]=@"Stop Skydive and Hide Composer";CHECK(probe()==Unknown);
    reset();addCall(Skydive);directEnd[@"AXEnabled"]=@NO;CHECK(probe()==Unknown);
    reset();addCall(Skydive);[windowsByNode removeObjectForKey:directEnd[@"id"]];CHECK(probe()==Unknown);
    reset();addCall(Skydive);processes[@"Skydive"][@"AXWindows"]=@[];CHECK(probe()==Unknown);
    reset();addCall(Skydive);processes[@"Skydive"][@"AXMenuBar"][@"AXChildren"]=@[start,stop];CHECK(probe()==Unknown);
    reset();addCall(Skydive);processes[@"Skydive"][@"AXMenuBar"][@"AXChildren"]=@[stop,node(@"AXMenuItem",@"Stop Voice",nil)];
    CHECK(probe()==Unknown);
    reset();addCall(Skydive);window[@"AXChildren"]=@[directEnd,mic,node(@"AXButton",@"Stop voice chat",window)];
    CHECK(probe()==Skydive&&liveStop==stop&&skyButton==directEnd);
    reset();addCall(Jarvis);window[@"AXChildren"]=@[mic,stop];CHECK(probe()==Unknown);
    reset();addCall(Jarvis);stop[@"AXTitle"]=@"Cancel call";CHECK(probe()==Jarvis);
    reset();addCall(Grok);window[@"AXTitle"]=@"Grok Bot Point and Chat";CHECK(probe()==Unknown);
    reset();addCall(Grok);processes[@"Grok"][@"AXWindows"]=@[];CHECK(probe()==Unknown);
    reset();addCall(Codex);window[@"AXTitle"]=@"Jarvis";CHECK(probe()==Unknown);
    reset();addCall(Codex);stop[@"AXTitle"]=@"开始新的语音聊天";
    CHECK(probe()==Idle&&startControl==stop&&startWindow==window);
    window[@"AXChildren"]=@[stop,node(@"AXButton",@"Call Jarvis",window)];
    CHECK(probe()==Idle&&!startControl&&!startWindow);
    printf("Call scan simulation: %lu checks, %lu failures\n",(unsigned long)checks,(unsigned long)failures);
    return failures?1:0;
}}
