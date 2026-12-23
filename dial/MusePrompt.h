// Read-only match for the exact Chinese in-app alert. No generic default button,
// no key injection, and no window outside the foreground Muse process.
typedef struct {
    int headings, details, positive, negative, extra, count;
} MuseParts;

static BOOL museLabel(id e, NSString *wanted, BOOL text) {
    BOOL found=NO;
    for(NSString *attr in (text?@[@"AXTitle",@"AXDescription",@"AXValue"]:@[@"AXTitle",@"AXDescription"])){
        id s=ax(e,attr);
        if(!s||[s isEqual:@""])continue;
        if(![s isKindOfClass:NSString.class])return NO;
        if(![s isEqual:wanted])return NO;
        found=YES;
    }
    return found;
}
static BOOL museHeading(id e){
    return museLabel(e,@"发起语音通话?",YES)||museLabel(e,@"发起语音通话？",YES);
}
static BOOL museMessage(id e){
    return museLabel(e,@"Muse 将使用你的麦克风。",YES)||museLabel(e,@"Muse将使用你的麦克风。",YES);
}
// Find the smallest container holding precisely both messages and both choices.
// Never accept a whole chat window as the alert.
static MuseParts museVisit(id e,id window,NSMutableArray *choices,int depth,int *budget){
    MuseParts p={0};
    if(depth>48||--*budget<0){readFailed=YES;return p;}
    NSString *role=ax(e,@"AXRole");
    if([role isEqual:@"AXButton"]){
        if(![ax(e,@"AXEnabled") isEqual:@YES]||![ax(e,@"AXWindow") isEqual:window]){
            p.extra++;return p;
        }
        if(museLabel(e,@"发起通话",NO)){p.positive++;choices[2]=e;}
        else if(museLabel(e,@"取消",NO)){p.negative++;choices[3]=e;}
        else p.extra++;
        return p;
    }
    if([role isEqual:@"AXStaticText"]||[role isEqual:@"AXHeading"]){
        if(museHeading(e))p.headings++;
        else if(museMessage(e))p.details++;
        else p.extra++;
        return p;
    }
    BOOL group=[role isEqual:@"AXGroup"]||[role isEqual:@"AXSheet"]||[role isEqual:@"AXDialog"];
    if(!group)p.extra++;
    if([role isEqual:@"AXTextArea"]||[role isEqual:@"AXTextField"]||[role isEqual:@"AXWebArea"])return p;
    for(id child in ax(e,@"AXChildren")){
        MuseParts q=museVisit(child,window,choices,depth+1,budget);
        if(readFailed)break;
        p.headings+=q.headings;p.details+=q.details;p.positive+=q.positive;
        p.negative+=q.negative;p.extra+=q.extra;p.count+=q.count;
    }
    if(group&&!p.extra&&!p.count&&p.positive==1&&p.negative==1&&p.headings==1&&p.details==1){
        choices[1]=e;p.count++;
    }
    return p;
}
static NSArray *musePrompt(id process){
    if(!process||readFailed||![ax(process,@"AXFrontmost") isEqual:@YES])return nil;
    NSArray *wins=ax(process,@"AXWindows");
    id w=ax(process,@"AXFocusedWindow");
    if(!w||wins.count!=1||![wins.firstObject isEqual:w]||![ax(w,@"AXRole") isEqual:@"AXWindow"]||
       ![ax(w,@"AXTitle") isEqual:@"Muse"])return nil;
    NSMutableArray *choices=[@[w,NSNull.null,NSNull.null,NSNull.null] mutableCopy];
    int budget=2500;
    MuseParts p=museVisit(w,w,choices,0,&budget);
    if(readFailed||p.count!=1||p.positive!=1||p.negative!=1||p.headings!=1||p.details!=1)return nil;
    return [choices copy];
}
