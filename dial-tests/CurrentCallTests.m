// Foundation only. Exercise the production current-input handler against
// synthetic probe results; no AX framework, applications or real event queue.
#import <Foundation/Foundation.h>
#import <assert.h>
#import "../dial/State.h"
#ifdef NDEBUG
#error Assertions required
#endif

static State state;
static double clockValue,guardUntil;
static NSArray *names;
static id liveWindow,liveStop,liveMic,grokMenu,skyButton,watch,pressed;
static NSString *notice;
static BOOL readFailed,failPress;
static Call observed;
static int presses,reads,checks;
static void (^pending)(void),(^onProbe)(void);
static double now(void){return clockValue;}
static void display(NSString *s){notice=s;}
static void showPanel(NSString *s,BOOL confirm){assert(confirm);display(s);}
static void clearSession(void){watch=nil;}
static Call probe(void){
    reads++;
    if(onProbe){void (^change)(void)=onProbe;onProbe=nil;change();}
    return observed;
}
static id ax(id e,NSString *key){return e[key];}
static BOOL named(id e,NSString *label){
    return [ax(e,@"AXTitle") isEqual:label]||[ax(e,@"AXDescription") isEqual:label];
}
static NSArray *muteLabels(BOOL muted,Call c){
    if(c==Muse)return @[muted?@"取消静音":@"静音"];
    if(c==Jarvis||c==Skydive)return @[muted?@"Unmute":@"Mute"];
    return @[muted?@"Unmute microphone":@"Mute microphone"];
}
static int micState(id control){
    for(Call c=Codex;c<TargetCount;c++){
        if(named(control,muteLabels(NO,c).firstObject))return 0;
        if(named(control,muteLabels(YES,c).firstObject))return 1;
    }
    return -1;
}
typedef const void *AXUIElementRef;
enum { kAXPressAction=1,kAXErrorSuccess=0 };
static int AXUIElementPerformAction(AXUIElementRef item,int action){
    assert(item&&action==kAXPressAction&&watch==nil);
    presses++;pressed=(__bridge id)item;
    return failPress?1:kAXErrorSuccess;
}
#define dispatch_after(when,queue,...) do{assert(!pending);pending=(__VA_ARGS__);}while(0)
#import "../dial/CurrentCall.h"
#undef dispatch_after

static NSMutableDictionary *node(NSString *role,NSString *label,id window){
    static NSInteger token;
    NSMutableDictionary *e=[@{@"tag":@(++token),@"AXRole":role,@"AXTitle":label,@"AXEnabled":@YES} mutableCopy];
    if(window)e[@"AXWindow"]=window;
    return e;
}
static void reset(Call c,BOOL muted){
    state=(State){.selected=(c+1)%TargetCount,.last=c,.retryAfter=111};
    observed=c;clockValue=100;guardUntil=0;
    reads=presses=0;readFailed=failPress=NO;
    pressed=grokMenu=skyButton=nil;notice=nil;pending=onProbe=nil;watch=[NSObject new];
    liveWindow=node(@"AXWindow",c==Skydive?@"Skydive Launcher":names[c],nil);
    liveMic=node(@"AXButton",muteLabels(muted,c).firstObject,liveWindow);
    if(c==Skydive){
        liveStop=node(@"AXMenuItem",@"Stop Voice",nil);
        skyButton=node(@"AXButton",@"Stop Skydive",liveWindow);
    }else{
        liveStop=node(@"AXButton",@[@"Stop voice chat",@"End call",@"",@"Hang up",@"结束通话"][c],liveWindow);
        if(c==Grok)grokMenu=node(@"AXMenuItem",@"End Voice Chat",nil);
        if(c==Muse){
            liveStop[@"AXIdentifier"]=@"voice-call-end-control";
            liveMic[@"AXIdentifier"]=@"voice-call-microphone-control";
        }
    }
}
static void flush(void){
    assert(pending);void (^callback)(void)=pending;pending=nil;clockValue+=.65;callback();
}
static void reject(Call c,Input key){
    currentInput(c,key,100);
    assert(!state.visible&&state.selected==state.last&&notice&&presses==0&&!pending&&!pressed);
    checks++;
}
static void success(Call c,Input key,BOOL muted){
    id expected=key==Push?liveMic:(c==Skydive?skyButton:(grokMenu?:liveStop));
    currentInput(c,key,100);
    assert(presses==1&&pressed==expected&&reads==1&&guardUntil>now()&&pending&&!state.visible);
    assert(state.retryAfter==guardUntil);
    if(key==Cross)observed=Idle;
    else liveMic[@"AXTitle"]=muteLabels(!muted,c).firstObject;
    flush();
    assert(reads==2&&presses==1&&!pending);
    assert([notice containsString:key==Cross?@"空闲":muted?@"已恢复":@"已静音"]);
    checks++;
}
static void exercise(Call c){
    reset(c,NO);success(c,Cross,NO);
    reset(c,NO);success(c,Push,NO);
    reset(c,YES);success(c,Push,YES);
    reset(c,NO);reject(c,Menu);assert(reads==0);
    reset(c,NO);state.visible=YES;reject(c,Push);assert(reads==0);
    reset(c,NO);state.visible=YES;reject(c,Cross);assert(reads==0);
    reset(c,NO);liveMic=nil;reject(c,Push);
    reset(c,NO);liveMic[@"AXEnabled"]=@NO;reject(c,Push);
    reset(c,NO);liveMic[@"AXWindow"]=node(@"AXWindow",@"other",nil);reject(c,Push);
    reset(c,NO);currentButton(c,HangUp)[@"AXEnabled"]=@NO;reject(c,Cross);
    reset(c,NO);currentButton(c,HangUp)[@"AXDescription"]=@"Delete";reject(c,Cross);
    reset(c,NO);clockValue=102.51;reject(c,Cross);
    reset(c,NO);clockValue=99;reject(c,Push);
    reset(c,NO);onProbe=^{readFailed=YES;};reject(c,Cross);
    reset(c,NO);onProbe=^{liveWindow=node(@"AXWindow",@"replacement",nil);};reject(c,Cross);
    reset(c,NO);onProbe=^{liveStop=node(@"AXButton",@"other",liveWindow);};reject(c,Push);
    reset(c,NO);onProbe=^{liveMic=node(@"AXButton",muteLabels(NO,c).firstObject,liveWindow);};reject(c,Push);
    reset(c,NO);onProbe=^{liveMic[@"AXTitle"]=muteLabels(YES,c).firstObject;};reject(c,Push);
    // Unknown represents competing calls or an ambiguous second observation.
    for(Call other=Unknown;other<TargetCount;other++)if(other!=c){
        reset(c,NO);observed=other;reject(c,Cross);
        reset(c,NO);observed=other;reject(c,Push);
    }
    reset(c,NO);failPress=YES;currentInput(c,Cross,100);
    assert(presses==1&&!pending&&guardUntil>now());checks++;
    reset(c,NO);currentInput(c,Cross,100);flush();
    assert(presses==1&&[notice containsString:@"未确认"]);checks++;
    reset(c,NO);currentInput(c,Push,100);flush();
    assert(presses==1&&[notice containsString:@"未确认"]);checks++;
    reset(c,NO);currentInput(c,Cross,100);state.visible=YES;notice=@"menu";flush();
    assert(presses==1&&reads==1&&[notice isEqual:@"menu"]);checks++;
    reset(c,NO);currentInput(c,Cross,100);guardUntil+=1;notice=@"other";flush();
    assert(presses==1&&reads==1&&[notice isEqual:@"other"]);checks++;
}
int main(void){@autoreleasepool{
    names=@[@"Codex",@"Jarvis",@"Skydive",@"Grok Bot",@"Muse"];
    State menu={.visible=YES,.selected=Muse,.last=Jarvis};
    assert(step(&menu,Cross,Unknown,100)==Close&&!menu.visible&&menu.selected==Jarvis);checks++;
    for(Call c=Codex;c<TargetCount;c++)exercise(c);
    reset(Muse,NO);liveMic[@"AXIdentifier"]=@"other";reject(Muse,Push);
    reset(Muse,NO);liveStop[@"AXTitle"]=@"End call";success(Muse,Cross,NO);
    reset(Muse,NO);liveStop[@"AXIdentifier"]=@"other";reject(Muse,Cross);
    reset(Muse,NO);liveStop[@"AXTitle"]=@"取消语音通话";success(Muse,Cross,NO);
    reset(Jarvis,NO);liveStop[@"AXTitle"]=@"Cancel call";success(Jarvis,Cross,NO);
    reset(Grok,NO);grokMenu=nil;success(Grok,Cross,NO);
    reset(Grok,NO);onProbe=^{grokMenu=nil;};reject(Grok,Cross);
    reset(Grok,NO);grokMenu[@"AXRole"]=@"AXButton";reject(Grok,Cross);
    reset(Skydive,NO);liveStop[@"AXTitle"]=@"Stop Skydive";reject(Skydive,Cross);
    reset(Skydive,NO);liveStop[@"AXTitle"]=@"Start Voice";reject(Skydive,Cross);
    reset(Skydive,NO);skyButton[@"AXEnabled"]=@NO;reject(Skydive,Cross);
    reset(Skydive,NO);skyButton[@"AXWindow"]=node(@"AXWindow",@"other",nil);reject(Skydive,Cross);
    reset(Skydive,NO);onProbe=^{skyButton=node(@"AXButton",@"Stop Skydive",liveWindow);};reject(Skydive,Cross);
    printf("Current call simulation: %d checks completed\n",checks);
    return 0;
}}
