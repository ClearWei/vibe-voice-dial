#include "Intent.h"
#include <assert.h>
#ifdef NDEBUG
#error Assertions required
#endif
int main(void){
    assert(klDecode("left.au05intent")==KLLeft);
    assert(klDecode("right.au05intent")==KLRight);
    assert(klDecode("push.au05intent")==KLPush);
    assert(klDecode("menu.au05intent")==KLMenu);
    assert(klDecode("cross.au05intent")==KLCross);
    assert(klDecode("push.vvdialau05")==KLInvalid);
    assert(klDecode("../push.au05intent")==KLInvalid);
    assert(klDecode(NULL)==KLInvalid);
    for(unsigned target=0;target<4;target++){
        KLModel m={0};
        assert(klInput(&m,KLCross,0)==KLNone);
        assert(klInput(&m,KLRight,1)==KLVolumeUp);
        assert(klInput(&m,KLLeft,2)==KLVolumeDown);
        assert(klInput(&m,KLMenu,3)==KLShow);
        assert(klInput(&m,KLLeft,4)==KLShow&&m.selected==3);
        assert(klInput(&m,KLRight,5)==KLShow&&m.selected==0);
        for(unsigned i=0;i<target;i++)assert(klInput(&m,KLRight,6+i)==KLShow);
        assert(klInput(&m,KLPush,10)==KLDial&&m.selected==target);
        assert(klInput(&m,KLPush,11)==KLAskMute);
        assert(klInput(&m,KLMenu,11.2)==KLCancel&&!m.muted);
        assert(klInput(&m,KLPush,12)==KLAskMute);
        assert(klInput(&m,KLMenu,13)==KLMute&&m.muted);
        assert(klInput(&m,KLMenu,14)==KLNone);
        assert(klInput(&m,KLPush,15)==KLAskRestore);
        assert(klInput(&m,KLMenu,16)==KLRestore&&!m.muted);
        assert(klInput(&m,KLCross,17)==KLAskEnd);
        assert(klInput(&m,KLMenu,23)==KLCancel&&m.simulatedCall);
        assert(klInput(&m,KLCross,24)==KLAskEnd);
        assert(klInput(&m,KLInvalid,25)==KLReject&&!m.pending);
        for(int k=KLLeft;k<=KLCross;k++)if(k!=KLMenu){
            assert(klInput(&m,KLCross,26+2*k)==KLAskEnd);
            assert(klInput(&m,(KLKey)k,27+2*k)==KLCancel&&m.simulatedCall);
        }
        assert(klInput(&m,KLCross,36)==KLAskEnd);
        assert(klInput(&m,KLMenu,37)==KLEnd&&!m.simulatedCall);
        assert(klInput(&m,KLPush,38)==KLShow);
        assert(klInput(&m,KLPush,56)==KLCancel&&!m.simulatedCall);
    }
    return 0;
}
