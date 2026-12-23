#import <Foundation/Foundation.h>
#import <assert.h>
#import "State.h"

static void manualCall(Call target,Call live){
    State s={.selected=target,.visible=YES};
    assert(step(&s,Push,Idle,10)==Dial);
    requested(&s,10);
    // A manual call may appear immediately, at the deadline, or much later.
    for(int t=10;t<22;t++){
        assert(step(&s,Push,live,t)==Wait);
        assert(step(&s,Menu,live,t)==Wait);
        assert(step(&s,Cross,live,t)==Ignore);
        assert(!s.visible&&s.last==target);
    }
    assert(step(&s,Cross,live,22)==Ignore);
    assert(step(&s,Push,live,22)==Show);
    assert(step(&s,Push,live,23)==Blocked&&!s.visible);
    assert(step(&s,Cross,live,24)==Ignore);
    assert(step(&s,Push,Idle,25)==Show);
    assert(step(&s,Cross,Idle,26)==Close);
}

static void reusedMenu(void){
    assert(skyObservation(0,1,NO,YES)==Idle);
    assert(skyObservation(0,1,YES,YES)==Unknown);
    assert(skyObservation(1,1,NO,YES)==Unknown);
    assert(skyObservation(1,0,NO,YES)==Unknown);
    assert(skyObservation(1,2,YES,YES)==Unknown);
    assert(skyObservation(2,1,YES,YES)==Unknown);
    assert(skyObservation(1,1,YES,NO)==Unknown);
    State s={.selected=Skydive,.visible=YES};
    assert(step(&s,Push,Idle,0)==Dial);
    requested(&s,0);
    for(int i=0;i<2;i++){
        // Identical AX evidence in two consecutive sessions, no sampled idle gap.
        Call live=skyObservation(1,1,YES,YES);
        assert(live==Skydive);
        assert(step(&s,Cross,live,13+3*i)==Ignore);
        assert(step(&s,Push,live,14+3*i)==Show);
        assert(step(&s,Push,live,15+3*i)==Blocked);
    }
}

static void confirmations(void){
    NSString *suffix=@" Skydive start started\n";
    NSString *success=[@"time" stringByAppendingString:suffix];
    assert(freshReceipt(success,suffix,YES,10,11,12));
    assert(!freshReceipt(success,suffix,NO,10,11,12));
    assert(!freshReceipt(success,suffix,YES,10,9,12));
    assert(!freshReceipt(success,suffix,YES,10,13,12));
    assert(!freshReceipt(success,suffix,YES,10,11,23));
    assert(!freshReceipt(@"time Skydive start busy\n",suffix,YES,10,11,12));
    assert(!freshReceipt(@"time Grok start started\n",suffix,YES,10,11,12));
    assert(!freshReceipt(@"time Grok start dry-ready\n",@" Grok start started\n",YES,10,11,12));
    assert(proposed(Push,-1)==NoAction&&proposed(Menu,0)==NoAction);
    assert(proposed(Push,0)==Silence&&proposed(Push,1)==Restore);
    assert(proposed(Cross,-1)==HangUp);
    for(int i=Codex;i<TargetCount;i++){
        Call other=(i+1)%TargetCount;
        assert(candidateAllowed(i,i,1,(i==Codex||i==Antigravity),(i!=Codex&&i!=Antigravity)));
        assert(!candidateAllowed(i,i,1,(i!=Codex&&i!=Antigravity),(i==Codex||i==Antigravity)));
        assert(!candidateAllowed(i,i,12.01,YES,YES));
        assert(!candidateAllowed(i,other,1,YES,YES));
        assert(!candidateAllowed(i,Idle,1,YES,YES));
        assert(!candidateAllowed(i,Unknown,1,YES,YES));
        for(Action a=Silence;a<=HangUp;a++){
            Offer initial={i,a,10},o=initial;
            assert(consume(&o,Menu,i,YES,a,11)==a);
            assert(consume(&o,Menu,i,YES,a,12)==NoAction); // no replay
            o=initial;assert(consume(&o,Menu,i,NO,a,11)==NoAction); // replaced control
            o=initial;assert(consume(&o,Menu,other,YES,a,11)==NoAction);
            o=initial;assert(consume(&o,Menu,i,YES,a,10.49)==NoAction);
            o=initial;assert(consume(&o,Menu,i,YES,a,15.01)==NoAction);
            o=initial;assert(consume(&o,Menu,i,YES,a==Silence?Restore:Silence,11)==NoAction);
            for(Input k=Left;k<=Confirm;k++)if(k!=Menu&&k!=Confirm){
                o=initial;assert(consume(&o,k,i,YES,a,11)==NoAction);
                assert(consume(&o,Menu,i,YES,a,12)==NoAction);
            }
            o=initial;assert(consume(&o,Confirm,i,YES,a,11)==a);
        }
    }
}

int main(void){
    confirmations();
    assert(skyVoiceState(1,1,1,NO,YES,YES)==Skydive);
    assert(skyVoiceState(0,0,0,YES,NO,YES)==Idle);
    assert(skyVoiceState(1,1,1,YES,YES,YES)==Unknown);
    assert(skyVoiceState(1,1,0,NO,YES,YES)==Unknown);
    assert(skyVoiceState(0,1,1,NO,YES,YES)==Unknown);
    assert(skyVoiceState(1,2,1,NO,YES,YES)==Unknown);
    assert(skyVoiceState(1,1,1,NO,YES,NO)==Unknown);
    for(Call c=Codex;c<TargetCount;c++){
        assert(currentAction(c,Push,NO,0)==Silence);
        assert(currentAction(c,Push,NO,1)==Restore);
        assert(currentAction(c,Push,NO,-1)==NoAction);
        assert(currentAction(c,Cross,NO,-1)==HangUp);
        assert(currentAction(c,Menu,NO,0)==Silence);
        assert(currentAction(c,Menu,NO,1)==Restore);
        assert(currentAction(c,Menu,NO,-1)==NoAction);
        assert(currentAction(c,Confirm,NO,0)==NoAction);
        assert(currentAction(c,Confirm,NO,1)==NoAction);
        for(Input k=Left;k<=Confirm;k++)assert(currentAction(c,k,YES,0)==NoAction);
        for(Call d=Unknown;d<TargetCount;d++)
            assert(sameAction(c,d,HangUp,HangUp,YES,YES,YES,.3)==(c==d));
        assert(!sameAction(c,c,Silence,Restore,YES,YES,YES,.3));
        assert(!sameAction(c,c,HangUp,HangUp,YES,NO,YES,.3));
        assert(!sameAction(c,c,HangUp,HangUp,YES,YES,NO,.3));
        assert(!sameAction(c,c,HangUp,HangUp,NO,YES,YES,.3));
        assert(!sameAction(c,c,HangUp,HangUp,YES,YES,YES,2.501));
    }
    _Static_assert(TargetCount==6,"Six independent targets");
    reusedMenu();
    for(int i=0;i<TargetCount;i++){
        State s={0};
        assert(step(&s,Push,Idle,0)==Show);
        assert(step(&s,Left,Unknown,1)==Show&&s.selected==Antigravity);
        assert(step(&s,Right,Unknown,2)==Show&&s.selected==Codex);
        for(int j=0;j<i;j++)assert(step(&s,Right,Unknown,3+j)==Show);
        assert(s.selected==i&&step(&s,Push,Idle,7)==Dial);
        requested(&s,7);
        assert(step(&s,Left,i,8)==Volume&&step(&s,Right,i,9)==Volume);
        assert(step(&s,Push,Idle,18.999)==Wait);
        assert(step(&s,Menu,Idle,19)==Show);
        assert(step(&s,Left,Idle,20)==Show);
        assert(step(&s,Cross,i,21)==Close&&s.selected==i);
        assert(step(&s,Push,Idle,22)==Show);
        assert(step(&s,Menu,Idle,23)==Dial);
        manualCall(i,Unknown);
        for(int other=0;other<TargetCount;other++)manualCall(i,other);
    }
    puts("Six targets: launch and observation guards OK");
}
