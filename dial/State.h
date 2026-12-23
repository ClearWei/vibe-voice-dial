// The launchers do not establish ownership. Explicit physical controls address
// the single current call, including a manual call, after fresh validation.
typedef enum {Unknown=-2, Idle=-1, Codex, Jarvis, Skydive, Grok, Muse, Antigravity, TargetCount} Call;
typedef enum {Left,Right,Push,Menu,Cross,Confirm} Input;
typedef enum {Ignore,Show,Close,Volume,Dial,Blocked,Wait} Effect;
typedef struct { int selected,last; BOOL visible; double retryAfter; } State;

static inline Call skyObservation(int launchers,int commands,BOOL enabled,BOOL readable){
    // The menu item can outlive the call. Even a matching pair is only busy evidence.
    if(!readable||commands>1||launchers>1)return Unknown;
    if(!launchers&&!enabled)return Idle;
    return launchers==1&&commands==1&&enabled?Skydive:Unknown;
}
static inline Call skyVoiceState(int launchers,int voiceEnds,int directEnds,
                                 BOOL startVoice,BOOL otherStop,BOOL readable){
    if(!readable||launchers>1||voiceEnds>1||directEnds>1)return Unknown;
    if(!launchers&&!voiceEnds&&!directEnds&&!otherStop)return Idle;
    return launchers==1&&voiceEnds==1&&directEnds==1&&!startVoice?Skydive:Unknown;
}
static inline void requested(State *s,double now){
    s->last=s->selected; // Remember the requested menu item only.
    s->retryAfter=now+12;
}
static inline Effect step(State *s,Input key,Call live,double now){
    if(key==Cross){
        if(!s->visible)return Ignore;
        s->selected=s->last;s->visible=NO;return Close;
    }
    if(key==Left||key==Right){
        if(!s->visible)return Volume;
        s->selected=(s->selected+TargetCount+(key==Left?-1:1))%TargetCount;
        return Show;
    }
    if(key==Confirm){
        if(!s->visible)return Ignore;
        if(now<s->retryAfter)return Wait;
        if(live!=Idle||s->selected<0||s->selected>=TargetCount){
            s->selected=s->last;s->visible=NO;return Blocked;
        }
        s->visible=NO;
        return Dial;
    }
    if(key!=Menu&&key!=Push)return Ignore;
    if(now<s->retryAfter)return Wait;
    if(!s->visible){s->visible=YES;return Show;}
    if(live!=Idle||s->selected<0||s->selected>=TargetCount){
        // A repeated push after a call disappears must reopen the menu first.
        s->selected=s->last;s->visible=NO;return Blocked;
    }
    s->visible=NO;
    return Dial;
}

// A candidate can show an offer, never authorize an action. Every action
// needs a separate deliberate Menu press and a fresh, matching observation.
typedef enum {NoAction, Silence, Restore, HangUp} Action;
typedef struct { Call target; Action action; double shown; } Offer;
static inline BOOL freshReceipt(NSString *line,NSString *suffix,BOOL changed,double start,double stamp,double t){
    return changed&&stamp>=start&&stamp<=t&&t-start<=12&&[line hasSuffix:suffix]&&
        [line componentsSeparatedByString:@"\n"].count==2;
}
static inline BOOL candidateAllowed(Call target,Call live,double elapsed,
                                    BOOL directSameWindow,BOOL freshStarted){
    if(target<Codex||target>=TargetCount||target!=live||elapsed<0||elapsed>12)return NO;
    return (target==Codex||target==Antigravity)?directSameWindow:freshStarted;
}
static inline Action proposed(Input key,int muted){
    if(key==Cross)return HangUp;
    if(key!=Push)return NoAction;
    return muted==0?Silence:muted==1?Restore:NoAction;
}
static inline Action currentAction(Call c,Input key,BOOL wasMenu,int mic){
    if(c<Codex||c>=TargetCount||wasMenu)return NoAction;
    if(key==Menu)return proposed(Push,mic);
    return proposed(key,mic);
}
static inline BOOL sameAction(Call first,Call second,Action action,Action next,
                              BOOL sameWindow,BOOL sameStop,BOOL sameButton,double elapsed){
    return first>=Codex&&first<TargetCount&&first==second&&action!=NoAction&&
        action==next&&sameWindow&&sameStop&&sameButton&&elapsed>=0&&elapsed<=2.5;
}
static inline Action consume(Offer *offer,Input key,Call live,BOOL unchanged,
                             Action current,double time){
    Offer saved=*offer;
    *offer=(Offer){0};
    double age=time-saved.shown;
    if(key!=Menu&&key!=Confirm||!unchanged||live<Codex||live>=TargetCount||live!=saved.target||
       age<0.5||age>5||saved.action!=current)return NoAction;
    return saved.action;
}
