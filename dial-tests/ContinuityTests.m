// Foundation-only harness. No Dial.m, Cocoa, accessibility framework or launchers.
#import <Foundation/Foundation.h>
#import <assert.h>
#import "../dial/State.h"
#import "../dial/Continuity.h"
#ifdef NDEBUG
#error Assertions required
#endif
static double clockValue, guardUntil;
static State state;
static NSArray *names;
static NSString *statusText,*notice,*expectedPath;
static NSDictionary *metadata;
static NSUInteger generation;
static BOOL torn,readFailed,hidden,disabled,ambiguousApp,failPress;
static id liveWindow,startWindow,liveStop,liveMic,grokMenu,process,pressed;
static Call observed;
static int muted,pressCount,checks;
static void (^pending)(void);
static double now(void){return clockValue;}
static NSString *base(void){return @"/virtual/Dial";}
static Call probe(void){return observed;}
static int micState(id e){return e&&e==liveMic?muted:-1;}
static id app(NSString *name,BOOL *bad){
    assert([name isEqual:@"Skydive"]);*bad=ambiguousApp;return process;
}
static id ax(id e,NSString *key){
    if(!e)return nil;
    if(e==process&&[key isEqual:@"AXWindows"])return hidden?@[]:@[liveWindow];
    if([key isEqual:@"AXRole"]&&e==liveWindow)return @"AXWindow";
    if([key isEqual:@"AXWindow"]&&(e==liveStop||e==liveMic))return liveWindow;
    if([key isEqual:@"AXEnabled"])return @(!disabled);
    return nil;
}
static BOOL named(id e,NSString *name){
    if(!e)return NO;
    if(e==liveWindow)return observed==Skydive&&[name isEqual:@"Skydive Launcher"];
    if(e==grokMenu)return observed==Grok&&[name isEqual:@"End Voice Chat"];
    if(e!=liveStop||observed<0)return NO;
    return [name isEqual:@[@"Stop voice chat",@"End call",@"Stop Skydive and Hide Composer",@"Hang up",@"结束通话"][observed]];
}
@interface Fixtures : NSObject
@property BOOL visible;
+(instancetype)defaultManager;
+(double)timeIntervalSinceReferenceDate;
-(NSDictionary *)attributesOfItemAtPath:(NSString *)path error:(id)error;
-(void)orderOut:(id)sender;
-(void)invalidate;
+(instancetype)scheduledTimerWithTimeInterval:(double)seconds repeats:(BOOL)repeat block:(void (^)(Fixtures *))block;
@end
static Fixtures *panel,*dismiss;
@implementation Fixtures
+(instancetype)defaultManager{return panel;}
+(double)timeIntervalSinceReferenceDate{return clockValue;}
-(NSDictionary *)attributesOfItemAtPath:(NSString *)path error:(id)error{
    assert([path isEqual:expectedPath]);return metadata;
}
-(void)orderOut:(id)sender{self.visible=NO;}
-(void)invalidate{}
+(instancetype)scheduledTimerWithTimeInterval:(double)seconds repeats:(BOOL)repeat block:(void (^)(Fixtures *))block{
    assert(seconds>0&&repeat&&block);return [Fixtures new];
}
@end
@interface NSString (VirtualStatus)
+(NSString *)sessionFakeRead:(NSString *)path encoding:(NSStringEncoding)enc error:(id)err;
@end
@implementation NSString (VirtualStatus)
+(NSString *)sessionFakeRead:(NSString *)path encoding:(NSStringEncoding)enc error:(id)err{
    assert([path isEqual:expectedPath]&&enc==NSUTF8StringEncoding);
    if(torn)metadata=nil;
    return statusText;
}
@end
static void display(NSString *s){notice=s;panel.visible=YES;}
static void showPanel(NSString *s,BOOL confirm){assert(confirm);display(s);}
typedef const void *AXObserverRef,*AXUIElementRef;
typedef void (*ObserverFn)(AXObserverRef,AXUIElementRef,CFStringRef,void *);
static ObserverFn notifyLoss;
static char observerToken;
enum {kAXErrorSuccess=0,kAXPressAction=1,kAXUIElementDestroyedNotification=2};
static int AXUIElementGetPid(AXUIElementRef ref,pid_t *pid){assert(ref);*pid=42;return 0;}
static int AXObserverCreate(pid_t pid,ObserverFn callback,AXObserverRef *out){
    assert(pid==42);notifyLoss=callback;*out=&observerToken;return 0;
}
static BOOL observerFails;
static int AXObserverAddNotification(AXObserverRef ob,AXUIElementRef e,int what,void *ctx){
    assert(ob&&e&&what==2&&!ctx);return observerFails?1:0;
}
// Current ID is authoritative only inside this fake provider. A changed
// ID never satisfies an earlier request, even with identical simulated AX objects.
static NSUUID *requestToken,*issuedID,*currentID;
static BOOL switchDuringApply;
static Call issuedTarget;
@interface SimChannel : NSObject<DialCallChannel>
@end
@implementation SimChannel
-(NSUUID *)currentIDForRequest:(NSUUID *)request target:(Call)c{
    if(![requestToken isEqual:request]||c!=issuedTarget||![issuedID isEqual:currentID])return nil;
    return currentID;
}
-(BOOL)apply:(Action)a request:(NSUUID *)request target:(Call)c callID:(NSUUID *)identity{
    if(switchDuringApply)currentID=[NSUUID UUID];
    if(![[self currentIDForRequest:request target:c] isEqual:identity])return NO;
    if(a!=HangUp&&proposed(Push,muted)!=a)return NO;
    pressed=a==HangUp?(grokMenu?:liveStop):liveMic;
    pressCount++;return !failPress;
}
@end
static void flushCallback(void){
    assert(pending);void (^callback)(void)=pending;pending=nil;callback();
}
#define NSDate Fixtures
#define NSTimer Fixtures
#define NSFileManager Fixtures
#define stringWithContentsOfFile sessionFakeRead
#define CFRunLoopAddSource(...) ((void)0)
#define CFRunLoopRemoveSource(...) ((void)0)
#define CFRelease(ref) ((void)(ref))
#define dispatch_after(when,queue,block) do{assert(!pending);pending=(block);}while(0)
#import "../dial/Session.h"
#undef dispatch_after
#undef CFRelease
#undef CFRunLoopRemoveSource
#undef CFRunLoopAddSource
#undef stringWithContentsOfFile
#undef NSFileManager
#undef NSTimer
#undef NSDate

static void writeFake(NSString *line,double stamp){
    statusText=line;
    metadata=@{NSFileType:NSFileTypeRegular,NSFileSize:@(line.length),
               NSFileModificationDate:[NSDate dateWithTimeIntervalSinceReferenceDate:stamp],
               NSFileSystemFileNumber:@(++generation)};
}
static NSString *lineFor(Call c){
    return @[@"",@"time Jarvis start started\n",@"time Skydive start started\n",@"time Grok start started\n",@"time Muse start started\n"][c];
}
static void reset(Call c){
    clearSession();assert(!pending);
    observerFails=switchDuringApply=NO;
    state=(State){.selected=c,.visible=YES};clockValue=100;guardUntil=0;
    torn=hidden=disabled=ambiguousApp=failPress=readFailed=NO;
    panel=[Fixtures new];process=[NSObject new];pressed=nil;
    startWindow=liveWindow=[NSObject new];liveStop=[NSObject new];liveMic=[NSObject new];
    grokMenu=c==Grok?[NSObject new]:nil;
    statusText=notice=nil;metadata=nil;muted=pressCount=0;observed=Idle;
    expectedPath=@[@"",@"/virtual/Jarvis-start.status",@"/virtual/Skydive-start.status",@"/virtual/Grok-start.status",@"/virtual/Muse-start.status"][c];
}
static void beginDial(Call c){
    assert(step(&state,Push,probe(),now())==Dial);
    prepareRequest(c);
    requestToken=requestID;issuedID=currentID=[NSUUID UUID];issuedTarget=c;
    callChannel=[SimChannel new];
    requested(&state,now());watchRequest();
}
static void advance(double delta){clockValue+=delta;if(watch)tick();}
static void connectFake(Call c){
    reset(c);beginDial(c);observed=c;
    if(c!=Codex)writeFake(lineFor(c),100.25);
    advance(.65);assert(ready&&watch&&target==c&&pressCount==0);
}
static void noControl(void){
    assert(!ready&&!offer.action);
    assert(!sessionInput(Push)&&!sessionInput(Cross)&&!sessionInput(Menu));
    assert(!pressCount&&!pending);checks++;
}
static void requestAction(Input key){
    assert(sessionInput(key)&&offer.action==proposed(key,muted)&&!pressCount);
}
static void rejectConfirmation(void){
    clockValue+=.75;sessionInput(Menu);
    assert(!offer.action&&!pressCount&&!pending);checks++;
}

static void startupCases(Call c){
    for(Call other=Unknown;other<TargetCount;other++){
        if(other==Idle)continue;
        reset(c);observed=other;
        assert(step(&state,Push,probe(),now())==Blocked);noControl();
    }
    reset(c);beginDial(c);observed=Unknown;advance(.65);noControl();
    reset(c);beginDial(c);observed=(c+1)%TargetCount;advance(.65);noControl();
    reset(c);beginDial(c);clearSession(); // Dial.m clears when startSelected fails.
    observed=c;advance(1);noControl();
    reset(c);beginDial(c);
    for(int i=0;i<13;i++)advance(1);
    assert(!watch);noControl();
    if(c==Codex){
        reset(c);beginDial(c);observed=c;liveWindow=[NSObject new];advance(.65);noControl();
        return;
    }
    reset(c);writeFake(lineFor(c),99);beginDial(c);observed=c;
    advance(.65);noControl(); // unchanged success file
    for(int i=0;i<12;i++)advance(1);
    assert(!watch);noControl();
    for(NSString *bad in @[@"time Skydive start busy\n",@"time Muse start launch-failed\n",
                          @"time Grok start unverified\n",@"time Other start started\n",
                          [@"garbage\n" stringByAppendingString:lineFor(c)]]){
        reset(c);beginDial(c);observed=c;writeFake(bad,100.1);
        advance(.65);assert(!watch);noControl();
    }
    for(int offset=-1;offset<=1;offset+=2){
        reset(c);beginDial(c);observed=c;writeFake(lineFor(c),100+offset);
        advance(.65);assert(!watch);noControl();
    }
    reset(c);beginDial(c);observed=c;writeFake(lineFor(c),100.1);torn=YES;
    advance(.65);noControl();
    reset(c);beginDial(c);writeFake(lineFor(c),100.1);advance(.65);
    observed=c;advance(.65);assert(!watch);noControl(); // success while idle
    reset(c);beginDial(c);observed=c;advance(.65);
    liveWindow=[NSObject new];writeFake(lineFor(c),101);advance(.65);noControl();
    reset(c);beginDial(c);observed=c;advance(.65);observed=Idle;advance(.65);
    observed=c;writeFake(lineFor(c),101.5);advance(.65);noControl();
    if(c==Grok){
        reset(c);beginDial(c);observed=c;writeFake(@"time Grok start dry-ready\n",100.2);
        advance(.65);assert(watch);noControl();
        writeFake(lineFor(c),101);advance(.65);assert(ready);checks++;
    }
}

static void beforeConfirm(Call c,Input key){
    connectFake(c);observed=Idle;assert(sessionInput(key));noControl();
    connectFake(c);requestAction(key);observed=Idle;rejectConfirmation();
    connectFake(c);requestAction(key);observed=Unknown;rejectConfirmation();
    connectFake(c);requestAction(key);observed=(c+1)%TargetCount;rejectConfirmation();
    connectFake(c);requestAction(key);liveWindow=[NSObject new];rejectConfirmation();
    connectFake(c);requestAction(key);liveStop=[NSObject new];rejectConfirmation();
    connectFake(c);requestAction(key);disabled=YES;rejectConfirmation();
    connectFake(c);requestAction(key);panel.visible=NO;rejectConfirmation();
    connectFake(c);requestAction(key);notifyLoss(lifetime,NULL,NULL,NULL);rejectConfirmation();
    connectFake(c);requestAction(key);advance(3);noControl();
    connectFake(c);requestAction(key);clockValue+=.2;sessionInput(Menu);
    assert(!pressCount&&!offer.action);checks++;
    connectFake(c);requestAction(key);
    for(int i=0;i<8;i++)advance(.65);
    rejectConfirmation();
    for(Input cancel=Left;cancel<=Cross;cancel++){
        if(cancel==Menu)continue;
        connectFake(c);requestAction(key);sessionInput(cancel);rejectConfirmation();
    }
    if(c!=Codex){
        connectFake(c);requestAction(key);metadata=nil;rejectConfirmation();
        connectFake(c);requestAction(key);writeFake(lineFor(c),clockValue);rejectConfirmation();
    }
    if(c==Skydive){
        connectFake(c);requestAction(key);hidden=YES;advance(.65);noControl();
        connectFake(c);requestAction(key);ambiguousApp=YES;rejectConfirmation();
        connectFake(c);requestAction(key);id menu=liveStop;
        liveWindow=[NSObject new];assert(liveStop==menu);advance(.65);noControl();
    }
    if(key==Push){
        connectFake(c);liveMic=nil;assert(sessionInput(Push)&&!offer.action&&!pressCount);checks++;
        connectFake(c);requestAction(key);liveMic=[NSObject new];rejectConfirmation();
        connectFake(c);requestAction(key);muted=1;rejectConfirmation();
        connectFake(c);requestAction(key);muted=-1;rejectConfirmation();
    }else if(c==Grok){
        connectFake(c);requestAction(key);grokMenu=[NSObject new];rejectConfirmation();
        connectFake(c);requestAction(key);grokMenu=nil;rejectConfirmation();
    }
    connectFake(c);requestAction(key);failPress=YES;clockValue+=.75;
    assert(sessionInput(Menu)&&pressCount==1&&!watch&&!pending);
    assert(!sessionInput(Menu)&&pressCount==1);checks++;
}

static void successfulActions(Call c){
    for(int initial=0;initial<=1;initial++){
        connectFake(c);muted=initial;requestAction(Push);clockValue+=.75;
        assert(sessionInput(Menu)&&pressed==liveMic&&pressCount==1&&!offer.action);
        muted=!initial;clockValue+=.35;flushCallback();
        assert([notice isEqual:muted?@"麦克风已静音":@"麦克风已恢复"]);
        sessionInput(Menu);assert(pressCount==1);checks++;
    }
    connectFake(c);requestAction(Push);clockValue+=.75;sessionInput(Menu);
    flushCallback();assert([notice containsString:@"未确认切换"]&&pressCount==1);checks++;
    connectFake(c);requestAction(Push);clockValue+=.75;sessionInput(Menu);
    liveWindow=[NSObject new];flushCallback();assert(!ready&&pressCount==1);checks++;
    connectFake(c);requestAction(Cross);clockValue+=.75;
    assert(sessionInput(Menu)&&pressCount==1&&pressed==(c==Grok?grokMenu:liveStop));
    assert(!ready&&!sessionInput(Menu)&&pressCount==1);
    observed=Idle;clockValue+=.85;flushCallback();
    assert([notice isEqual:@"已检测到空闲"]);checks++;
    connectFake(c);requestAction(Cross);clockValue+=.75;sessionInput(Menu);
    clockValue+=.85;flushCallback();assert([notice containsString:@"未确认挂断"]&&pressCount==1);checks++;
}
static void continuityCases(Call c){
    for(int i=0;i<3;i++){
        Input key=i==2?Cross:Push;
        connectFake(c);muted=i==1;requestAction(key);
        // A -> B with no idle tick, no notification and identical controls.
        currentID=[NSUUID UUID];rejectConfirmation();noControl();
        connectFake(c);muted=i==1;requestAction(key);
        currentID=nil;advance(.65);noControl();
        connectFake(c);muted=i==1;requestAction(key);
        requestToken=[NSUUID UUID];rejectConfirmation();noControl();
        connectFake(c);muted=i==1;requestAction(key);
        switchDuringApply=YES;rejectConfirmation();noControl();
        connectFake(c);muted=i==1;requestAction(key);
        offeredID=[NSUUID UUID];rejectConfirmation();noControl();
    }
    for(int i=0;i<4;i++){
        reset(c);beginDial(c);observed=c;
        if(c!=Codex)writeFake(lineFor(c),100.2);
        if(i==0)callChannel=nil;
        if(i==1)observerFails=YES;
        if(i==2)currentID=[NSUUID UUID];
        if(i==3)issuedTarget=(c+1)%TargetCount;
        advance(.65);noControl();
    }
}
int main(void){@autoreleasepool{
    names=@[@"Codex",@"Jarvis",@"Skydive",@"Grok Bot",@"Muse"];
    for(Call c=Codex;c<TargetCount;c++){
        startupCases(c);beforeConfirm(c,Push);beforeConfirm(c,Cross);successfulActions(c);continuityCases(c);
    }
    clearSession();
    printf("Session simulation: %d checks completed\n",checks);
    return 0;
}}
