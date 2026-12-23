"""Build a VibeVoice extension and add a separate AU05 profile. No Studio restart."""
import json, plistlib, shutil, subprocess, uuid, tempfile, sys
from pathlib import Path
from copy import deepcopy

home=Path.home()
support=home/'Library/Application Support'
register='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
ext='vvdialau05'
root=support/'VibeVoice/Dial'
deck=support/'Ulanzi/UlanziDeck/ProfilesV2'
source=Path(__file__).resolve().parent
profile=deck/'da41f300-1b56-4be4-831b-bf6310526efe.ulanziProfile'
name='VibeVoice 圆盘'
def run(*args):
    subprocess.run(args,cwd=source,check=True)
def read(p):
    return json.loads(p.read_text())
def write(p,data):
    p.write_text(json.dumps(data,ensure_ascii=False,separators=(',',':')))
def build(folder,title,key,src,*flags):
    app=folder/(title+'.app')
    mac=app/'Contents/MacOS'
    mac.mkdir(parents=True)
    meta=dict(CFBundleIdentifier='local.clear.VibeVoice.dial.'+('test.' if folder.name!='Dial' else '')+key,CFBundleName=title,
              CFBundleExecutable=key,CFBundlePackageType='APPL',CFBundleVersion='1',LSUIElement=True)
    if key=='Dial':
        meta.update(NSAccessibilityUsageDescription='识别助手通话及操作麦克风与挂断按钮',
                    UTExportedTypeDeclarations=[dict(UTTypeIdentifier='local.clear.'+ext,UTTypeConformsTo=['public.data'],UTTypeTagSpecification={'public.filename-extension':[ext]})],CFBundleDocumentTypes=[dict(LSItemContentTypes=['local.clear.'+ext],CFBundleTypeExtensions=[ext],CFBundleTypeRole='Viewer',LSHandlerRank='Owner')])
    (mac.parent/'Info.plist').write_bytes(plistlib.dumps(meta))
    run('clang','-O2',src,*flags,'-o',mac/key)
    run('codesign','-s','-',app)
    run('codesign','--verify','--strict',app)

def makeprofile(tmp):
    original,=deck.glob('ee44fff1-*')
    originalPage,=original.glob('Profiles/*/manifest.json')
    template,=deck.glob('a02d5608-*/Profiles/*/manifest.json')
    head=read(original/'manifest.json')
    assert head['Device']['Model']=='AU05' and head['Name']=='ChatGPT-dots'
    head.pop('App',None)
    pageId=str(uuid.uuid4())
    head.update(Name=name,Pages=dict(Current=pageId,Pages=[pageId]))
    page=tmp/'Profiles'/pageId
    shutil.copytree(originalPage.parent/'Images',page/'Images')
    shutil.copy(original/head['Icon'],tmp/head['Icon'])
    data=read(originalPage)
    controls={x['Type']:x['Actions'] for x in data['Controllers']}
    keys=controls['Keypad']
    knob=next(x['Actions']['0_3'] for x in read(template)['Controllers'] if x['Type']=='Encoder')
    assert knob['Action'].endswith('keylogic.trigger')
    slots=knob['ActionParam']['Actions']
    assert len(slots)==4 and not slots[0] and slots[1]['ActionParam']['Hotkey']=='Volumn_Down' and slots[3]['ActionParam']['Hotkey']=='Volumn_Up'
    def event(i,key,text):
        a=deepcopy(keys['0_'+str(i)])
        assert a['Action'].endswith('.system.open')
        a.update(ActionID=str(uuid.uuid4()),ActionParam=dict(Action=a['Action'],Path=str(root/(key+'.'+ext))))
        view=a['ViewParam'][0]
        view.update(Text=text,Icon=str(profile/page.relative_to(tmp)/view['IconRel']))
        return a
    slots[1:]=[event(0,'left','左转'),event(1,'push','按下'),event(0,'right','右转')]
    knob['ActionID']=str(uuid.uuid4())
    knob['ViewParam'][0].update(Text='语音旋钮',Icon=str(deck.parent/'System/Plugins/com.ulanzi.deck.keylogic/Images/btn_actionTrigger.svg'))
    controls['Encoder']['0_3']=knob
    for i,(key,text) in enumerate([('menu','圆盘'),('push','选择'),('cross','结束')]):
        keys['0_'+str(i)]=event(i,key,text)
    write(tmp/'manifest.json',head)
    write(page/'manifest.json',data)
    for action in slots[1:]+list(keys.values()):
        assert Path(action['ActionParam']['Path']).exists()
        assert (page/action['ViewParam'][0]['IconRel']).exists()

if __name__=='__main__':
    if '--remove' in sys.argv:
        if subprocess.call(['pgrep','-x','UlanziDeck'])!=1:sys.exit('请先退出 Ulanzi Studio')
        assert read(profile/'manifest.json')['Name']==name
        backup=root.parent/('removed-'+str(uuid.uuid4()))
        backup.mkdir()
        shutil.move(profile,backup/profile.name)
        subprocess.run(['pkill','-x','-f',str(root/'VibeVoice Dial.app/Contents/MacOS/Dial')])
        shutil.move(root,backup/root.name)
        print(backup)
        sys.exit()
    assert not profile.exists() and not root.exists()
    assert not any(read(f)['Name']==name for f in deck.glob('*/manifest.json'))
    with tempfile.TemporaryDirectory(dir=root.parent) as td:
        tmp=Path(td)
        d=tmp/'Dial'
        build(d,'VibeVoice Dial','Dial','Dial.m','-fobjc-arc','-framework','Cocoa','-framework','CoreAudio','-framework','Metal','-framework','QuartzCore')
        for key in ['left','right','push','menu','cross']:
            (d/(key+'.'+ext)).touch()
        for file in source.glob('*'):
            if file.is_file():shutil.copy(file,d/file.name)
        d.rename(root)
        try:
            run(register,"-f",root/"VibeVoice Dial.app")
            makeprofile(tmp/profile.name)
            (tmp/profile.name).rename(profile)
        except Exception:
            root.rename(d)
            raise
        print(profile)
