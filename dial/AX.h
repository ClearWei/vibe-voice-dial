static BOOL readFailed,diagnose;
static NSString *sourceApp,*deniedApp;
static id ax(id e,NSString *key){
    if(!e)return nil;
    CFTypeRef v=NULL;
    AXError err=AXUIElementCopyAttributeValue((__bridge AXUIElementRef)e,(__bridge CFStringRef)key,&v);
    if(err!=kAXErrorSuccess){
        if(err==kAXErrorAPIDisabled){
            if(!deniedApp)deniedApp=sourceApp;
            if(diagnose&&!readFailed)printf("readError=%s/%s/%d ",sourceApp.UTF8String,key.UTF8String,err);
            readFailed=YES;
        }
        return nil;
    }
    return CFBridgingRelease(v);
}
static NSString *skyPath(void){return [NSHomeDirectory() stringByAppendingPathComponent:@".codex/skydive/Skydive.app"];}

static NSArray<NSString *> *candidateBundleIDs(NSString *name){
    NSDictionary *map=@{
        @"ChatGPT":@[@"com.openai.codex",@"com.openai.chat"],
        @"Jarvis":@[@"com.openai.sky.app"],
        @"Skydive":@[@"com.openai.sky.dive"],
        @"Grok":@[@"com.anysphere.sand",@"ai.x.grok",@"com.x.grok"],
        @"Muse":@[@"com.meta.endo"],
        @"Antigravity":@[@"com.google.antigravity"]
    };
    return map[name]?:@[];
}

static NSArray<NSString *> *candidateAppPaths(NSString *name){
    NSString *homeApps=[NSHomeDirectory() stringByAppendingPathComponent:@"Applications"];
    if([name isEqualToString:@"ChatGPT"]){
        return @[@"/Applications/ChatGPT.app",@"/Applications/Codex.app",
                 [homeApps stringByAppendingPathComponent:@"ChatGPT.app"],
                 [homeApps stringByAppendingPathComponent:@"Codex.app"]];
    }
    if([name isEqualToString:@"Jarvis"]){
        return @[@"/Applications/ChatGPT.app/Contents/Resources/Spot.app",
                 @"/Applications/Codex.app/Contents/Resources/Spot.app",
                 [homeApps stringByAppendingPathComponent:@"ChatGPT.app/Contents/Resources/Spot.app"],
                 [homeApps stringByAppendingPathComponent:@"Codex.app/Contents/Resources/Spot.app"]];
    }
    if([name isEqualToString:@"Skydive"]){
        return @[skyPath(),@"/Applications/Skydive.app",[homeApps stringByAppendingPathComponent:@"Skydive.app"]];
    }
    if([name isEqualToString:@"Grok"]){
        return @[@"/Applications/Grok Bot.app",[homeApps stringByAppendingPathComponent:@"Grok Bot.app"],
                 @"/Applications/Grok.app",[homeApps stringByAppendingPathComponent:@"Grok.app"]];
    }
    if([name isEqualToString:@"Muse"]){
        return @[@"/Applications/Muse.app",[homeApps stringByAppendingPathComponent:@"Muse.app"]];
    }
    if([name isEqualToString:@"Antigravity"]){
        return @[@"/Applications/Antigravity.app",[homeApps stringByAppendingPathComponent:@"Antigravity.app"]];
    }
    return @[];
}

static NSURL *resolveAppURL(NSString *name){
    for(NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications){
        if(a.terminated||!a.bundleURL)continue;
        if(a.bundleIdentifier&&[candidateBundleIDs(name) containsObject:a.bundleIdentifier])return a.bundleURL;
        if([candidateAppPaths(name) containsObject:a.bundleURL.path])return a.bundleURL;
    }
    for(NSString *bid in candidateBundleIDs(name)){
        NSURL *u=[NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bid];
        if(u&&[NSFileManager.defaultManager fileExistsAtPath:u.path])return u;
    }
    if([name isEqualToString:@"Jarvis"]){
        NSURL *host=resolveAppURL(@"ChatGPT");
        if(host){
            NSString *nested=[host.path stringByAppendingPathComponent:@"Contents/Resources/Spot.app"];
            if([NSFileManager.defaultManager fileExistsAtPath:nested])return [NSURL fileURLWithPath:nested];
        }
    }
    for(NSString *p in candidateAppPaths(name)){
        if([NSFileManager.defaultManager fileExistsAtPath:p])return [NSURL fileURLWithPath:p];
    }
    return nil;
}

static NSArray *matchingProcesses(NSString *name){
    NSArray<NSString *> *bids=candidateBundleIDs(name);
    NSArray<NSString *> *paths=candidateAppPaths(name);
    NSMutableArray<NSRunningApplication *> *matched=[NSMutableArray array];
    for(NSString *bid in bids){
        for(NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications){
            if(a.terminated)continue;
            if([a.bundleIdentifier isEqualToString:bid]&&![matched containsObject:a]){
                [matched addObject:a];
            }
        }
    }
    for(NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications){
        if(a.terminated)continue;
        if(a.bundleURL.path&&[paths containsObject:a.bundleURL.path]&&![matched containsObject:a]){
            [matched addObject:a];
        }
    }
    NSMutableArray *els=[NSMutableArray arrayWithCapacity:matched.count];
    for(NSRunningApplication *a in matched){
        id el=CFBridgingRelease(AXUIElementCreateApplication(a.processIdentifier));
        if(el)[els addObject:el];
    }
    return els;
}

static id app(NSString *name,BOOL *ambiguous){
    if(ambiguous)*ambiguous=NO;
    NSArray *all=matchingProcesses(name);
    return all.firstObject;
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
    if(!e||depth>72)return;
    NSString *r=ax(e,@"AXRole");
    if([r isEqual:role]){[out addObject:e];return;}
    if([r isEqual:@"AXStaticText"]||[r isEqual:@"AXTextField"]||[r isEqual:@"AXTextArea"]||[r isEqual:@"AXImage"]||[r isEqual:@"AXScrollBar"]||[r isEqual:@"AXValueIndicator"])return;
    for(id c in ax(e,@"AXChildren"))collect(c,role,out,depth+1);
}
static void collectTwo(id e,NSString *r1,NSString *r2,NSMutableArray *o1,NSMutableArray *o2,int depth){
    if(!e||depth>72)return;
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
