// Separate executable only. No registration, event-file creation or real profile.
// Requires an independently provisioned test association and an explicit foreground
// launch with stdout captured. Opening a file by itself never arms this receiver.
#ifndef AU05_INTENT_ONLY
#define AU05_INTENT_ONLY 0
#endif
#if AU05_INTENT_ONLY == 1
#import <AppKit/AppKit.h>
#include <stdio.h>
#include "Intent.h"
@interface IntentReceiver : NSObject<NSApplicationDelegate>
@end
@implementation IntentReceiver {
    KLModel model;
    unsigned long sequence;
}
-(void)application:(NSApplication *)sender openFiles:(NSArray<NSString *> *)files{
    NSString *root=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/AU05-IntentOnly/Events"];
    for(NSString *file in files){
        KLKey k=KLInvalid;
        if([file.stringByDeletingLastPathComponent isEqual:root])
            k=klDecode(file.lastPathComponent.UTF8String);
        double t=NSProcessInfo.processInfo.systemUptime;
        KLIntent a=klInput(&model,k,t);
        static const char *const targets[]={"Codex","Skydive","Grok Bot","Muse"};
        static const char *const keys[]={"left","right","push","menu","cross","invalid"};
        static const char *const labels[]={"none","show","cancel","volume-down","volume-up","dial",
            "ask-mute","ask-restore","ask-end","mute","restore","end","reject"};
        if(printf("SIM %lu %.3f %s %s %s\n",++sequence,t,keys[k],
                  model.selected<4?targets[model.selected]:"invalid",labels[a])<0||fflush(stdout)!=0){
            [sender terminate:nil];return;
        }
    }
    [sender replyToOpenOrPrint:NSApplicationDelegateReplySuccess];
}
@end
int main(int argc,const char **argv){@autoreleasepool{
    if(argc!=2||strcmp(argv[1],"--record-intents-only"))return 2;
    [NSApplication sharedApplication];
    static IntentReceiver *receiver;
    receiver=[IntentReceiver new];NSApp.delegate=receiver;
    [NSApp run];return 0;
}}
#else
int main(void){return 2;}
#endif
