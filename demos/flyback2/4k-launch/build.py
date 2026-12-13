#!/usr/bin/python3
from pathlib import Path
import io, json, hashlib, itertools, lzma, os, re, subprocess as sp, zipfile
ROOT=Path(__file__).resolve().parent
os.chdir(ROOT)
def digest(data): return hashlib.sha256(data).hexdigest()
def mini(s):
    s=re.sub('//[^\n]*','',s)
    s=re.sub(r'\s+',' ',s.strip())
    literals=re.split(r"""("[^"]*"|'[^']*')""",s)
    return ''.join(t if i%2 else re.sub(r'(?<=[^\w]) | (?=[^\w])','',t)
                   for i,t in enumerate(literals))
def assemble(scene):
    src=Path('src/main.m').read_text()
    music=Path('src/music.c').read_text()
    shader=mini(scene).replace('>using','>\nusing')
    host=mini(src.replace('MUSIC',music)).replace('SHADER',shader.replace('\n','\\n'))
    return host.encode(),shader.encode()
def pack(raw,lc,pb,kind):
    return lzma.compress(raw,format=lzma.FORMAT_ALONE if kind==1 else lzma.FORMAT_XZ,check=-1 if kind==1 else lzma.CHECK_NONE,
        filters=[dict(id=lzma.FILTER_LZMA1 if kind==1 else lzma.FILTER_LZMA2,preset=9|lzma.PRESET_EXTREME,dict_size=65536,lc=lc,lp=0,pb=pb)])
def wrap(data,kind):
    decoder='compression_tool -decode -a lzma' if kind==1 else 'zcat'
    script="""#!/bin/sh
set -e
PATH=/usr/bin:/bin
u(){ tail -n+N "$0"|DECODER; }
if [ "$1" = - ];then u;exit;fi
d=$(mktemp -t FLYBACK)
trap 'rm -f "$d"' EXIT
u|cc -w -Os -fmodules -xobjective-c - -o "$d"
"$d" "$@"
exit
""".replace('DECODER',decoder)
    return script.replace('+N','+'+str(script.count('\n')+1)).encode()+data

def sizes(data):
    return dict(bytes=len(data), sha256=digest(data))

def best_payload(raw):
    tried=[]
    for lc,pb,kind in itertools.product(range(5),range(2),[1,2]):
        w=wrap(pack(raw,lc,pb,kind),kind)
        tried.append((len(w),w,dict(lc=lc,pb=pb,kind=kind)))
    lc=min(tried,key=lambda x:x[0])[2]['lc']
    for mf,nice,depth in itertools.product([lzma.MF_HC3,lzma.MF_HC4,lzma.MF_BT2,lzma.MF_BT3,lzma.MF_BT4],
                                           [8,12,16,24,32,48,64,128,273],[0,8,24]):
        options=dict(lc=lc,lp=0,pb=0,mf=mf,mode=lzma.MODE_NORMAL,nice_len=nice,depth=depth,dict_size=65536)
        w=wrap(lzma.compress(raw,format=lzma.FORMAT_ALONE,filters=[dict(id=lzma.FILTER_LZMA1,**options)]),1)
        tried.append((len(w),w,dict(kind=1,**options)))
    _,data,params=min(tried,key=lambda x:x[0])
    return data,dict(trials=len(tried),best=params,
        minima={name:min(n for n,_,p in tried if p['kind']==kind) for kind,name in [(1,'alone'),(2,'xz')]})

def write(path,data,mode):
    path.parent.mkdir(parents=True,exist_ok=True)
    path.write_bytes(data)
    path.chmod(mode)

def main():
    for folder in ['reports','build','dist']: Path(folder).mkdir(exist_ok=True)
    report={'inputs':{name:sizes(Path(name).read_bytes()) for name in
        ['build.py','src/main.m','src/music.c','src/short.metal','src/scene.metal','src/Info.plist']}}
    for file in ['short','scene']:
        raw,msl=assemble(Path('src/'+file+'.metal').read_text())
        Path('build/'+file+'.m').write_bytes(raw)
        w,stats=best_payload(raw)
        script=Path('build/'+file+'.command')
        write(script,w,0o755)
        assert sp.check_output([script,'-'])==raw
        report[file]=dict(launcher=sizes(w),objc=sizes(raw),metal=sizes(msl),compression=stats,
                          header_bytes=len(wrap(b'',stats['best']['kind'])))
        print(file,len(raw),len(msl),len(w),stats['minima'])
    files={'FLYBACK.app/Contents/MacOS/F':(w,0o755),
           'FLYBACK.app/Contents/Info.plist':(Path('src/Info.plist').read_bytes(),0o644)}
    buf=io.BytesIO()
    with zipfile.ZipFile(buf,'w') as archive:
        for name,(data,mode) in files.items():
            info=zipfile.ZipInfo(name,(2026,12,13,0,0,0))
            info.create_system=3
            info.external_attr=(0o100000|mode)<<16
            archive.writestr(info,data,compress_type=zipfile.ZIP_STORED if mode==0o755 else zipfile.ZIP_DEFLATED,compresslevel=9)
    blob=buf.getvalue()
    report.update(zip=sizes(blob),app_total=sum(len(d) for d,_ in files.values()),files={k:sizes(d) for k,(d,_) in files.items()})
    print('app',report['app_total'],'ZIP',len(blob),digest(blob))
    assert max(len(blob), report['app_total'],len(w))<=4096
    with zipfile.ZipFile(buf) as archive:
        for name,(data,mode) in files.items():
            assert archive.read(name)==data
            write(Path('dist')/name,data,mode)
    write(Path('dist/FLYBACK.command'),w,0o755)
    write(Path('dist/FLYBACK.zip'),blob,0o644)
    Path('reports/build.json').write_text(json.dumps(report,indent=2)+'\n')
if __name__=='__main__':main()
