// Start confirmation only. This object never represents an ongoing call.
// The user must see the offer and press again while the same alert is focused.
static NSArray *museChoices;
static NSDictionary *museStatus;
static double museShown,museObserved;
static void closeMuseOffer(void){
    museChoices=nil;museStatus=nil;
    [dismiss invalidate];[panel orderOut:nil];
    clearSession();
}
static BOOL currentMuseOffer(void){
    if(!museChoices||!watch||target!=Muse||ready||state.visible||!panel.visible||
       now()-museShown>5||now()-museObserved>1.5||now()>=state.retryAfter||
       ![museStatus isEqual:receipt()]||!AXIsProcessTrusted())return NO;
    BOOL ambiguous=NO;
    readFailed=NO;
    id process=app(@"Muse",&ambiguous);
    if(ambiguous||!process||![museChoices isEqual:musePrompt(process)]||readFailed)return NO;
    return [ax(process,@"AXFrontmost") isEqual:@YES]&&!readFailed;
}
static BOOL offerMuse(NSArray *prior,NSDictionary *data){
    if(!prior||target!=Muse||!watch||state.visible||ready||now()+1>=state.retryAfter||
       !freshReceipt(data[@"line"],@" Muse start unverified\n",![data isEqual:baseline],
                     began,[data[@"time"] timeIntervalSinceReferenceDate],wall()))return NO;
    readFailed=NO;
    BOOL multiple=NO;
    id process=app(@"Muse",&multiple);
    if(multiple||![prior[0] isEqual:process])return NO;
    NSArray *match=musePrompt(process);
    if(!match||![prior[1] isEqual:match[0]]||readFailed||![data isEqual:receipt()])return NO;
    museChoices=match;museStatus=data;
    showPanel(@"Muse 将使用麦克风 · 按旋钮或 ✓ 发起通话 · × 取消",YES);
    museShown=museObserved=now();
    return YES;
}
static BOOL museInput(Input key){
    if(!museChoices)return NO;
    if(key!=Push&&key!=Cross&&key!=Confirm)return YES;
    if(now()-museShown<.5||now()<guardUntil)return YES;
    BOOL ok=!helperConflict()&&currentMuseOffer();
    id button=museChoices[(key==Push||key==Confirm)?2:3];
    ok=ok&&now()-museShown<=5&&now()-museObserved<=1.5&&now()<state.retryAfter&&
       [museStatus isEqual:receipt()]&&[ax(button,@"AXEnabled") isEqual:@YES]&&!readFailed;
    // Consume before dispatch, even on failure. Never retry or use Return.
    museChoices=nil;museStatus=nil;
    guardUntil=now()+1;
    BOOL sent=ok&&pressMuseButton(button);
    clearSession();
    display(!sent?@"Muse · 未操作，请查看弹框":
            (key==Push||key==Confirm)?@"Muse · 已按发起通话，请查看连接状态":@"Muse · 已按取消");
    return YES;
}
