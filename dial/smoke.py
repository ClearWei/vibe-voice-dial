"""Exercise LaunchServices using disposable apps. The receiver only logs event names."""
import tempfile, time
import install as i
from pathlib import Path

with tempfile.TemporaryDirectory(dir=i.root.parent) as tmp:
    d=Path(tmp).resolve(); tmp=str(d)
    log=d/'events'
    # Compile only the application delegate. No AX, volume, calls, UI or live profile.
    original=(i.source/'Dial.m').read_text()
    i.ext='vvtestau05'
    original=original.replace('vvdialau05',i.ext)
    code=original[original.index('@interface Delegate'):original.index('int main(')]
    (d/'Fake.m').write_text('''#import <Cocoa/Cocoa.h>
#import "State.h"
static NSString *base(void){return @"'''+tmp+'''";}
static void handle(Input k){
    FILE *f=fopen("'''+str(log)+'''","a");
    fprintf(f,"%d\\n",k);fclose(f);
    if(k==Cross)[NSApp terminate:nil];
}
'''+code+'''int main(void){@autoreleasepool{
    [NSApplication sharedApplication];
    static Delegate *delegate;delegate=[Delegate new];NSApp.delegate=delegate;
    [NSTimer scheduledTimerWithTimeInterval:8 repeats:NO block:^(NSTimer *t){[NSApp terminate:nil];}];
    [NSApp run];return 0;
}}''')
    i.build(d,'VibeVoice Dial','Dial',d/'Fake.m','-I',i.source,'-fobjc-arc','-framework','Cocoa')
    i.run(i.register,'-f',d/'VibeVoice Dial.app')
    time.sleep(.6)
    keys=['push','right','right','left','menu','cross']
    for k in set(keys):
        (d/(k+'.'+i.ext)).touch()
    for j,k in enumerate(keys):
        i.run('open','-g',d/(k+'.'+i.ext))
        time.sleep(1 if j==0 else .09)
    time.sleep(1)
    i.run(i.register,'-u',d/'VibeVoice Dial.app')
    print(log.read_text())
    assert log.read_text().split()==list('211034')
