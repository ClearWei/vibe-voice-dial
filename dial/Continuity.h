// Included after State.h. Only the actual start operation may supply this channel.
// The provider must bind the request at creation, never by looking up a current
// window. The non-reusable call ID changes even when all AX objects survive.
@protocol DialCallChannel <NSObject>
- (NSUUID *)currentIDForRequest:(NSUUID *)request target:(Call)target;
// The provider must check request, ID and expected mic state atomically at
// execution. No "current call" fallback or generic AXPress is allowed.
- (BOOL)apply:(Action)action request:(NSUUID *)request target:(Call)target
       callID:(NSUUID *)identity;
@end

static inline BOOL bindingMatches(id<DialCallChannel> channel,NSUUID *request,
                                  Call c,NSUUID *identity){
    return channel&&request&&identity&&c>=Codex&&c<TargetCount&&
        [identity isEqual:[channel currentIDForRequest:request target:c]];
}
static inline BOOL applyBound(id<DialCallChannel> channel,NSUUID *request,
                              Call c,NSUUID *identity,NSUUID *offered,Action a){
    if((a!=Silence&&a!=Restore&&a!=HangUp)||![offered isEqual:identity]||
       !bindingMatches(channel,request,c,identity))return NO;
    return [channel apply:a request:request target:c callID:identity];
}
