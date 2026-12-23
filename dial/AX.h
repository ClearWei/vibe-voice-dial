static BOOL readFailed,diagnose;
static NSString *sourceApp,*deniedApp;
static id ax(id e,NSString *key){
    if(!e)return nil;
    CFTypeRef v=NULL;
    AXError err=AXUIElementCopyAttributeValue((__bridge AXUIElementRef)e,(__bridge CFStringRef)key,&v);
    if(err!=kAXErrorSuccess&&err!=kAXErrorAttributeUnsupported&&err!=kAXErrorNoValue){
        if(err==kAXErrorAPIDisabled&&!deniedApp)deniedApp=sourceApp;
        if(diagnose&&!readFailed)printf("readError=%s/%s/%d ",sourceApp.UTF8String,key.UTF8String,err);
        readFailed=YES;
    }
    return CFBridgingRelease(v);
}
static NSString *skyPath(void){return [NSHomeDirectory() stringByAppendingPathComponent:@".codex/skydive/Skydive.app"];}
static id app(NSString *name,BOOL *ambiguous){
    NSDictionary *paths=@{@"Grok":@"/Applications/Grok Bot.app",@"Muse":@"/Applications/Muse.app",
        @"Jarvis":@"/Applications/ChatGPT.app/Contents/Resources/Spot.app",
        @"ChatGPT":@"/Applications/ChatGPT.app",
        @"Skydive":skyPath(),
        @"Antigravity":@"/Applications/Antigravity.app"};
    NSDictionary *ids=@{@"ChatGPT":@"com.openai.codex",@"Jarvis":@"com.openai.sky.app",@"Skydive":@"com.openai.sky.dive",
                        @"Grok":@"com.anysphere.sand",@"Muse":@"com.meta.endo",
                        @"Antigravity":@"com.google.antigravity"};
    id process=nil;
    for(NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications){
        BOOL pathMatch=[a.bundleURL.path isEqual:paths[name]];
        BOOL idMatch=ids[name]&&[a.bundleIdentifier isEqual:ids[name]];
        if(pathMatch||idMatch){
            if(process||!pathMatch||(ids[name]&&!idMatch)){
                *ambiguous=YES;return nil;
            }
            process=CFBridgingRelease(AXUIElementCreateApplication(a.processIdentifier));
            if(!process)*ambiguous=YES;
        }
    }
    return process;
}
// Cache labels only for the duration of one read-only snapshot.
static NSMapTable *snapshotLabels;
static BOOL named(id e,NSString *label){
    if(!e)return NO;
    if(!snapshotLabels)return [ax(e,@"AXTitle") isEqual:label]||[ax(e,@"AXDescription") isEqual:label];
    NSArray *pair=[snapshotLabels objectForKey:e];
    if(!pair){
        pair=@[ax(e,@"AXTitle")?:@"",ax(e,@"AXDescription")?:@""];
        [snapshotLabels setObject:pair forKey:e];
    }
    return [pair containsObject:label];
}
static void collect(id e,NSString *role,NSMutableArray *out,int depth){
    if(!e)return;
    if(depth>48){readFailed=YES;return;}
    NSString *r=ax(e,@"AXRole");
    if([r isEqual:role]){[out addObject:e];return;}
    if([r isEqual:@"AXStaticText"]||[r isEqual:@"AXTextField"]||[r isEqual:@"AXTextArea"]||[r isEqual:@"AXImage"]||[r isEqual:@"AXScrollBar"]||[r isEqual:@"AXValueIndicator"])return;
    for(id c in ax(e,@"AXChildren"))collect(c,role,out,depth+1);
}
static void collectTwo(id e,NSString *r1,NSString *r2,NSMutableArray *o1,NSMutableArray *o2,int depth){
    if(!e)return;
    if(depth>48){readFailed=YES;return;}
    NSString *r=ax(e,@"AXRole");
    if([r isEqual:r1]){[o1 addObject:e];return;}
    if([r isEqual:r2]){[o2 addObject:e];return;}
    if([r isEqual:@"AXStaticText"]||[r isEqual:@"AXTextField"]||[r isEqual:@"AXTextArea"]||[r isEqual:@"AXImage"]||[r isEqual:@"AXScrollBar"]||[r isEqual:@"AXValueIndicator"])return;
    for(id c in ax(e,@"AXChildren"))collectTwo(c,r1,r2,o1,o2,depth+1);
}
static NSArray *items(id e,NSString *role){
    NSMutableArray *a=[NSMutableArray array];collect(e,role,a,0);return a;
}
static BOOL has(NSArray *a,NSString *name){for(id e in a)if(named(e,name))return YES;return NO;}
static NSArray *buttons(id w){return items(w,@"AXButton");}
