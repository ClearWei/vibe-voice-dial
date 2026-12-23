// Foundation only. All times, UI, input, process and receipt values are fake.
#import <Foundation/Foundation.h>
#include <stdio.h>
#import "../dial/State.h"

static unsigned checks, failures;
#define CHECK(expr) do { checks++; if (!(expr)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #expr); } } while (0)
@interface FakePanel : NSObject
@property BOOL visible;
-(void)invalidate;
-(void)orderOut:(id)sender;
@end
@implementation FakePanel
-(void)invalidate {}
-(void)orderOut:(id)sender { (void)sender; self.visible = NO; }
@end

static FakePanel *panel, *dismiss;
static State state;
static Call target;
static double tickTime, began, guardUntil;
static BOOL ready, readFailed, multipleApps, unreadable, frontmost, enabled, trusted, conflict, failSend;
static id watch, process, pressed;
static NSArray *priorNodes, *nodes;
static NSDictionary *baseline, *dataNow;
static int sends;
static double now(void) { return tickTime; }
static double wall(void) { return 1000 + tickTime; }
static NSDictionary *receipt(void) { return dataNow; }
static BOOL AXIsProcessTrusted(void) { return trusted; }
static BOOL helperConflict(void) { return conflict; }
static void clearSession(void) { watch=nil; target=Unknown; ready=NO; }
static void display(NSString *text) { CHECK(text.length > 0); }
static void showPanel(NSString *text,BOOL confirm) {
    CHECK(text.length && confirm);
    panel.visible=YES;
}
static id app(NSString *name,BOOL *bad) {
    *bad=multipleApps;
    return [name isEqual:@"Muse"] ? process : nil;
}
static NSArray *musePrompt(id p) {
    if (unreadable) readFailed=YES;
    return p && p==process ? nodes : nil;
}
static id ax(id item,NSString *key) {
    if (item==process && [key isEqual:@"AXFrontmost"]) return @(frontmost);
    if ((item==nodes[2] || item==nodes[3]) && [key isEqual:@"AXEnabled"]) return @(enabled);
    return nil;
}
static BOOL pressMuseButton(id button);
#import "../dial/MuseOffer.h"

static BOOL pressMuseButton(id button) {
    sends++;
    pressed=button;
    CHECK(!museChoices && !museStatus);
    if (sends==1) CHECK(!museInput(Push) && !museInput(Cross)); // reentry during dispatch
    return !failSend;
}
static NSDictionary *report(NSString *code,double stamp) {
    return @{@"line":[NSString stringWithFormat:@"time Muse start %@\n",code],
             @"time":[NSDate dateWithTimeIntervalSinceReferenceDate:stamp]};
}
static void reset(void) {
    closeMuseOffer();
    panel=[FakePanel new]; dismiss=[FakePanel new];
    watch=[NSObject new]; process=[NSObject new];
    nodes=@[[NSObject new],[NSObject new],[NSObject new],[NSObject new]];
    priorNodes=@[process,nodes[0]];
    target=Muse; state=(State){.selected=Muse,.last=Muse,.retryAfter=112};
    tickTime=103; began=1100; guardUntil=100.35;
    baseline=report(@"unverified",1099);
    dataNow=report(@"unverified",1102);
    enabled=trusted=frontmost=YES;
    multipleApps=unreadable=readFailed=conflict=failSend=ready=NO;
    sends=0; pressed=nil;
}
static void offer(void) {
    reset();
    CHECK(offerMuse(priorNodes,dataNow));
    CHECK(currentMuseOffer() && !sends);
    tickTime+=.75;
}
static void noOffer(void) {
    CHECK(!offerMuse(priorNodes,dataNow));
    CHECK(!museChoices && !panel.visible && !sends);
}
static void reject(Input key) {
    CHECK(museInput(key));
    CHECK(!sends && !watch && !museChoices);
    CHECK(!museInput(Push) && !museInput(Cross) && !sends);
}
static void startCases(void) {
    reset(); priorNodes=nil; noOffer();
    reset(); target=Jarvis; noOffer();
    reset(); watch=nil; noOffer();
    reset(); ready=YES; noOffer();
    reset(); state.visible=YES; noOffer();
    reset(); tickTime=111; noOffer();
    reset(); baseline=dataNow; noOffer();
    reset(); dataNow=report(@"unverified",1098); noOffer();
    reset(); dataNow=report(@"unverified",1104); noOffer();
    reset(); dataNow=report(@"started",1102); noOffer();
    reset(); dataNow=report(@"busy",1102); noOffer();
    reset(); multipleApps=YES; noOffer();
    reset(); process=[NSObject new]; noOffer();
    reset(); priorNodes=@[process,[NSObject new]]; noOffer();
    reset(); unreadable=YES; noOffer();
    reset(); nodes=nil; noOffer();
    reset(); CHECK(!offerMuse(priorNodes,report(@"unverified",1101)) && !sends);
}
static void inputCases(Input key) {
    offer();
    tickTime=museShown+.49;
    CHECK(museInput(key) && !sends && museChoices);
    tickTime=museShown+.5;
    guardUntil=tickTime+.1;
    CHECK(museInput(key) && !sends && museChoices);
    tickTime+=.2;
    CHECK(museInput(key) && sends==1 && pressed==nodes[key==Push?2:3]);
    CHECK(!watch && !museChoices && guardUntil>now());
    tickTime+=2;
    CHECK(!museInput(key) && sends==1);
    offer(); failSend=YES;
    CHECK(museInput(key) && sends==1 && !museInput(key) && sends==1);
    offer(); conflict=YES; reject(key);
    offer(); trusted=NO; reject(key);
    offer(); frontmost=NO; reject(key);
    offer(); enabled=NO; reject(key);
    offer(); ready=YES; reject(key);
    offer(); target=Skydive; reject(key);
    offer(); state.visible=YES; reject(key);
    offer(); panel.visible=NO; reject(key);
    offer(); multipleApps=YES; reject(key);
    offer(); process=nil; reject(key);
    offer(); watch=nil; reject(key);
    offer(); unreadable=YES; reject(key);
    offer(); nodes=nil; reject(key);
    offer(); dataNow=nil; reject(key);
    offer(); dataNow=report(@"unverified",1103); reject(key);
    offer(); tickTime=museShown+1.51; reject(key);
    offer(); tickTime=museShown+5.01; museObserved=tickTime; reject(key);
    offer(); state.retryAfter=tickTime; reject(key);
    for (NSUInteger i=0;i<4;i++) {
        offer();
        NSMutableArray *changed=[nodes mutableCopy];
        changed[i]=[NSObject new];
        nodes=[changed copy];
        reject(key);
    }
}
int main(void) {
    @autoreleasepool {
        startCases();
        inputCases(Push); inputCases(Cross);
        offer();
        CHECK(museInput(Menu) && museInput(Left) && museInput(Right) && !sends);
        closeMuseOffer();
        CHECK(!panel.visible && !watch && !museInput(Push) && !sends);
        printf("Muse 确认流程检查 %u 项，失败 %u 项\n",checks,failures);
        return failures ? 1 : 0;
    }
}
