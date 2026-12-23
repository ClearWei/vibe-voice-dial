#pragma once
#include <stdbool.h>
#include <string.h>
#include <math.h>

// Standalone model. No production imports, callbacks, file I/O or control handles.
typedef enum { KLLeft, KLRight, KLPush, KLMenu, KLCross, KLInvalid } KLKey;
typedef enum { KLNone, KLShow, KLCancel, KLVolumeDown, KLVolumeUp, KLDial,
               KLAskMute, KLAskRestore, KLAskEnd, KLMute, KLRestore, KLEnd, KLReject } KLIntent;
typedef struct {
    unsigned selected,last;
    bool menu,simulatedCall,muted;
    KLIntent pending;
    double shown,menuAt;
} KLModel;

static inline KLKey klDecode(const char *leaf){
    static const char *const files[]={"left.au05intent","right.au05intent","push.au05intent",
                                      "menu.au05intent","cross.au05intent"};
    for(int k=0;leaf&&k<KLInvalid;k++)if(!strcmp(leaf,files[k]))return (KLKey)k;
    return KLInvalid;
}
static inline KLIntent klInput(KLModel *m,KLKey key,double t){
    if(!isfinite(t)||t<0||key< KLLeft||key>=KLInvalid||m->selected>=4||m->last>=4){
        m->pending=KLNone;return KLReject;
    }
    if(m->pending){
        KLIntent a=m->pending;m->pending=KLNone;
        double age=t-m->shown;
        if(!m->simulatedCall||key!=KLMenu||age<.5||age>5)return KLCancel;
        if(a==KLEnd){m->simulatedCall=m->muted=false;return KLEnd;}
        if((a==KLMute&&!m->muted)||(a==KLRestore&&m->muted)){
            m->muted=a==KLMute;return a;
        }
        return KLReject;
    }
    if(m->menu&&(t<m->menuAt||t-m->menuAt>=18)){
        m->menu=false;m->selected=m->last;return KLCancel;
    }
    if(key==KLLeft||key==KLRight){
        if(!m->menu)return key==KLLeft?KLVolumeDown:KLVolumeUp;
        m->selected=(m->selected+(key==KLLeft?3:1))%4;m->menuAt=t;return KLShow;
    }
    if(m->simulatedCall){
        if(key==KLMenu)return KLNone;
        m->shown=t;
        if(key==KLCross){m->pending=KLEnd;return KLAskEnd;}
        m->pending=m->muted?KLRestore:KLMute;return m->muted?KLAskRestore:KLAskMute;
    }
    if(key==KLCross){
        if(!m->menu)return KLNone;
        m->menu=false;m->selected=m->last;return KLCancel;
    }
    if(!m->menu||key==KLMenu){m->menu=true;m->menuAt=t;return KLShow;}
    m->menu=false;m->last=m->selected;m->simulatedCall=true;
    return KLDial;
}
