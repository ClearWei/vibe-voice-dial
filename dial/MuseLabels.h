// Only Muse's dedicated call controls can be recognized by identifier.
// The floating panel can move between PiP and AmbientPanel during a call.
static NSArray *museEndNames(void){
    return @[@"结束通话",@"取消语音通话",@"结束语音通话",@"挂断",@"End call",@"Cancel call",@"End voice call",@"Cancel voice call",@"Hang up"];
}
static BOOL museEndLabel(id e){
    for(NSString *key in @[@"AXTitle",@"AXDescription"]){
        id v=ax(e,key);
        if(v&&![v isEqual:@""]&&![museEndNames() containsObject:v])return NO;
    }
    return YES;
}
