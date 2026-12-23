// Foundation only. No application launch, real timer or accessibility calls.
#import <Foundation/Foundation.h>
#include <assert.h>
#import "../dial/State.h"
#ifdef NDEBUG
#error Assertions required
#endif

@interface FakeTimer : NSObject
@property BOOL stopped;
@property(copy) void (^tick)(FakeTimer *);
+(instancetype)scheduledTimerWithTimeInterval:(double)delay repeats:(BOOL)repeat block:(void (^)(FakeTimer *))block;
-(void)invalidate;
@end
@implementation FakeTimer
+(instancetype)scheduledTimerWithTimeInterval:(double)delay repeats:(BOOL)repeat block:(void (^)(FakeTimer *))block{
    assert(delay>0&&repeat&&block);
    FakeTimer *t=[self new];t.tick=block;return t;
}
-(void)invalidate{self.stopped=YES;}
@end

static FakeTimer *watch,*timer;
static State state;
static Call target,activity;
static double began,clockValue,guardUntil;
static NSUUID *requestID;
static BOOL readFailed,ready;
static NSDictionary *baseline,*status;
static NSMutableDictionary *host,*thread,*spotApp,*dot,*callButton,*identity;
static id panelWindow;
static NSArray *controls;
static int dots,calls,checks;
static double now(void){return clockValue;}
static double wall(void){return clockValue;}
static NSDictionary *receipt(void){return status;}
static BOOL AXIsProcessTrusted(void){return YES;}
static Call probe(void){return activity;}
static void display(NSString *s){assert(s.length);}
static void clearSession(void){[watch invalidate];watch=nil;target=Unknown;requestID=nil;}
static id app(NSString *name,BOOL *ambiguous){
    *ambiguous=NO;
    if([name isEqual:@"ChatGPT"])return host;
    assert([name isEqual:@"Jarvis"]);return spotApp;
}
static id ax(id e,NSString *key){return e[key];}
static NSArray *items(id bar,NSString *role){assert([role isEqual:@"AXMenuBarItem"]);return bar;}
static NSArray *buttons(id w){assert(w==panelWindow);return controls;}
static BOOL has(NSArray *elements,NSString *name){
    for(id e in elements)if([e[@"AXTitle"] isEqual:name]||[e[@"AXDescription"] isEqual:name])return YES;
    return NO;
}
static id unique(NSArray *elements,NSArray *labels){
    id found=nil;
    for(id e in elements)for(NSString *label in labels)if(has(@[e],label)){
        if(found)return nil;
        found=e;break;
    }
    return found;
}
typedef const void *AXUIElementRef;
enum {kAXPressAction=1,kAXErrorSuccess=0};
static int AXUIElementPerformAction(AXUIElementRef ref,int action){
    assert(action==kAXPressAction);
    id e=(__bridge id)ref;
    if(e==dot)dots++;
    else{assert(e==callButton);calls++;}
    return kAXErrorSuccess;
}
#define NSTimer FakeTimer
#import "../dial/JarvisPanel.h"
#undef NSTimer

static void begin(NSString *code){
    dots=calls=0;began=100;clockValue=101;target=Jarvis;activity=Idle;
    state=(State){.visible=YES,.selected=Jarvis};
    assert(step(&state,Push,Idle,began)==Dial);requested(&state,began);
    requestID=[NSUUID UUID];
    status=@{@"line":[NSString stringWithFormat:@"time Jarvis start %@\n",code],
             @"time":[NSDate dateWithTimeIntervalSinceReferenceDate:100.5],@"inode":@1};
    thread=[@{@"AXTitle":@"Jarvis",@"AXRole":@"AXWindow"} mutableCopy];
    host=[@{@"AXWindows":@[thread]} mutableCopy];
    dot=[@{@"AXDescription":@"Dot",@"AXTitle":@"",@"AXEnabled":@YES} mutableCopy];
    spotApp=[@{@"AXWindows":@[],@"AXExtrasMenuBar":@[dot]} mutableCopy];
    panelWindow=[NSObject new];
    identity=[@{@"AXTitle":@"Open Jarvis in ChatGPT",@"AXWindow":panelWindow} mutableCopy];
    callButton=[@{@"AXDescription":@"Call Jarvis",@"AXEnabled":@YES,@"AXWindow":panelWindow} mutableCopy];
    controls=@[identity,callButton];
    FakeTimer *old=watch=[FakeTimer new];
    recoverJarvisPanel(status);
    assert(old.stopped&&watch&&watch!=old);timer=watch;
}
static void tick(void){clockValue+=.2;timer.tick(timer);}
static void show(void){spotApp[@"AXWindows"]=@[panelWindow];}
static void opened(void){begin(@"no-panel");tick();assert(dots==1&&!calls);show();}
static void expect(int wantedDots,int wantedCalls){
    tick();clockValue+=5;tick();tick(); // Include late callbacks after invalidation.
    assert(!watch&&timer.stopped&&dots==wantedDots&&calls==wantedCalls);
    checks++;
}
int main(void){@autoreleasepool{
    begin(@"no-panel");tick();tick();assert(dots==1&&!calls);show();expect(1,1);
    begin(@"no-jarvis-control");show();identity[@"AXTitle"]=@"Open Jarvis in Codex";expect(0,1);
    opened();thread[@"AXTitle"]=@"Another thread";expect(1,0);
    opened();host[@"AXWindows"]=@[thread,[thread copy]];expect(1,0);
    opened();identity[@"AXTitle"]=@"Open someone else in ChatGPT";expect(1,0);
    opened();callButton[@"AXEnabled"]=@NO;expect(1,0);
    opened();callButton[@"AXWindow"]=[NSObject new];expect(1,0);
    opened();controls=@[identity,callButton,callButton];expect(1,0);
    opened();controls=@[identity,callButton,@{@"AXTitle":@"End call"}];expect(1,0);
    opened();activity=Muse;expect(1,0);
    opened();activity=Unknown;expect(1,0);
    opened();status=@{@"line":status[@"line"],@"time":status[@"time"],@"inode":@2};expect(1,0);
    opened();target=Codex;expect(1,0);
    opened();requestID=[NSUUID UUID];expect(1,0);
    opened();clockValue+=4;expect(1,0);
    begin(@"no-panel");activity=Skydive;expect(0,0);
    begin(@"no-panel");dot[@"AXEnabled"]=@NO;expect(0,0);
    begin(@"no-panel");spotApp[@"AXExtrasMenuBar"]=@[dot,dot];expect(0,0);
    begin(@"unverified");expect(0,0);
    begin(@"started");expect(0,0);
    begin(@"no-panel");FakeTimer *stale=timer;[stale invalidate];begin(@"no-panel");
    stale.tick(stale);assert(watch==timer&&!dots&&!calls);show();expect(0,1);
    printf("Jarvis panel simulation: %d scenarios passed\n",checks);
    return 0;
}}
