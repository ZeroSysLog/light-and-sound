#!/usr/bin/python3
"""Reproducible arm64 FLYBACK II. Measure the signed Mach-O, including padding."""
import argparse, hashlib, json, os, plistlib, re, shutil, struct, subprocess as sp
import tempfile, zipfile, zlib
from pathlib import Path

ROOT=Path(__file__).resolve().parent
os.chdir(ROOT)
CLANG=['xcrun','--sdk','macosx','clang']
FLAGS=['-arch','arm64','-mmacosx-version-min=15.0','-Oz','-fno-math-errno','-ffp-contract=off']
FRAMEWORKS=['AppKit','AudioToolbox','CoreAudio','Metal','QuartzCore','CoreGraphics']
BASE=['-dead_strip','-dead_strip_dylibs','-x']
COMPACT=BASE+['-no_data_const','-no_exported_symbols','-no_function_starts','-no_data_in_code_info']
NAME='FLYBACK2N'
APP=NAME+'.app'
EXE=Path('Contents/MacOS')/NAME
INPUTS=['src/main.m','src/synth.c','src/scene.metal','build.py']
def digest(data): return hashlib.sha256(data).hexdigest()
def sha(path): return digest(Path(path).read_bytes())
def run(*args):
    return sp.run(args,stdout=sp.PIPE,check=True).stdout

def shader(w):
    original=Path('src/scene.metal')
    s=original.read_text()
    inc,s=s.split('\n',1)
    s=re.sub(r'//[^\n]*','',s)
    s=re.sub(r'\s+',' ',s.strip())
    s=re.sub(r'\s*([(){};,:?+*/=<>!\[\]\-])\s*',r'\1',s)
    raw=(inc+'\n'+s+'\n').encode()
    p=w/'packed.metal'
    p.write_bytes(raw)
    (w/'metal_stdlib').touch()
    def tokens(path):
        t=sp.run([*CLANG,'-x','c++','-nostdinc','-I',w,'-fsyntax-only','-Xclang','-dump-tokens',path],
                 stderr=sp.PIPE,check=True,text=True).stderr.splitlines()
        if not t[-1].startswith("eof ''") or any('Loc=<' not in x for x in t):
            raise ValueError("Unexpected preprocessor output")
        return digest('\n'.join(line.split('\t')[0] for line in t).encode())
    tok=tokens(original)
    if tokens(p)!=tok: raise ValueError('shader token mismatch')
    return raw,tok

def segments(data):
    if data[:8]!=bytes.fromhex('cffaedfe0c000001'): raise ValueError('not arm64 Mach-O')
    cur=32
    out={}
    for _ in range(struct.unpack_from('<I',data,16)[0]):
        cmd,size=struct.unpack_from('<II',data,cur)
        if cmd==0x19:
            n=data[cur+8:cur+24].split(b'\0')[0].decode()
            offset,count=struct.unpack_from('<QQ',data,cur+40)
            if count:
                sections={}
                for j in range(struct.unpack_from('<I',data,cur+64)[0]):
                    base=cur+72+80*j
                    label=data[base:base+16].split(b'\0')[0].decode()
                    length,at=struct.unpack_from('<QI',data,base+40)
                    if at: sections[label]=length
                out[n]={'bytes':count,'offset':offset,'sections':sections}
        cur+=size
    if sum(v['bytes'] for v in out.values())!=len(data): raise ValueError('unaccounted bytes')
    return out

def archive(d):
    p=d/(NAME+'.zip')
    with zipfile.ZipFile(p,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
        for item in [EXE,Path('Contents/Info.plist'),Path('Contents/_CodeSignature/CodeResources')]:
            entry=zipfile.ZipInfo(APP+'/'+str(item))
            entry.create_system=3
            entry.external_attr=(0o100755 if item==EXE else 0o100644)<<16
            z.writestr(entry,(d/APP/item).read_bytes(),compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    return p

def verify(app,raw):
    run('codesign','--verify','--strict',app)
    run('xcrun','dyld_info','-validate_only',app/EXE)
    if run((app/EXE).resolve(),'--version')!=b'FLYBACK2N 1.0\n': raise ValueError('launch error')
    if run((app/EXE).resolve(),'--shader')!=raw: raise ValueError('shader mismatch')

def trial(w,tag,raw,compress,link,extra,page):
    d=w/tag
    app=d/APP
    exe=app/EXE
    exe.parent.mkdir(parents=True)
    info=dict(CFBundleExecutable=NAME, CFBundleName='FLYBACK II Native', CFBundlePackageType='APPL',
              CFBundleIdentifier='local.flyback2.native',CFBundleShortVersionString='1.0',
              CFBundleVersion='1',LSMinimumSystemVersion='15.0',NSHighResolutionCapable=True)
    (app/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
    body=zlib.compress(raw,9) if compress else raw+b'\0'
    (d/'scene.inc').write_text(f'#define DEFLATED {int(compress)}\n#define MSL_BYTES {len(raw)}\n'
        +'static const unsigned char scene[]={'+','.join(map(str,body))+'};\n')
    opts=[*FLAGS,'-Wall','-Wextra','-Wno-unused-parameter','-fno-objc-arc',*extra,
          '-I',d,'src/main.m',w/'synth.o','-Wl,'+','.join(link),'-o',exe]
    for lib in FRAMEWORKS: opts+=['-framework',lib]
    if compress: opts+=['-lz']
    run(*CLANG,*opts)
    post='-N' if tag in ('micro','deflate') else None if tag=='lean' else '-x'
    if post: run('xcrun','strip',post,exe)
    run('codesign','--force','--sign','-','--timestamp=none','--pagesize',str(page),app)
    verify(app,raw)
    data=exe.read_bytes()
    if body not in data: raise ValueError('payload missing')
    zipfile_path=archive(d)
    stats=dict(tag=tag,post_strip=post,host_flags=extra,link=link,page=page,codec='zlib' if compress else 'plain',
        stored_shader_bytes=len(body),binary_bytes=len(data),binary_sha256=sha(exe),
        zip_bytes=zipfile_path.stat().st_size,zip_sha256=sha(zipfile_path),segments=segments(data))
    print(tag,len(data),stats['zip_bytes'],stats['binary_sha256'],flush=True)
    return stats

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--check-only',action='store_true',help='keep all results below build/')
    parser.add_argument('--compare',action='store_true',help='compile alternate layouts')
    args=parser.parse_args()
    Path('build').mkdir(exist_ok=True)
    w=Path(tempfile.mkdtemp(dir='build',prefix='pack-'))
    sources={i:sha(i) for i in INPUTS}
    raw,tok=shader(w)
    run(*CLANG,*FLAGS,'-c','src/synth.c','-o',w/'synth.o')
    print(w,len(raw),len(zlib.compress(raw,9)),sha(w/'synth.o'),flush=True)
    small=['-flto','-fno-objc-msgsend-selector-stubs']
    cases=[('micro',False,COMPACT,small,16384)]
    if args.compare:
        cases += [('deflate',True,COMPACT,small,16384), ('lean',False,COMPACT,small,16384),
                  ('compact',True,COMPACT,small,16384),('plain',False,BASE,[],4096),('compressed',True,BASE,[],4096),
                  ('unified',True,COMPACT,[],4096),('objc',True,COMPACT+['-objc_stubs_small'],['-flto'],16384),
                  ('legacy',True,COMPACT+['-no_fixup_chains'],small,16384),
                  ('direct',False,COMPACT,small,16384)]
    records=[]
    for case in cases:
        try: records.append(trial(w,case[0],raw,*case[1:]))
        except sp.CalledProcessError as e:
            print(case[0],e)
            if len(cases)==1: raise
    best=min(records,key=lambda r:(r['binary_bytes'],r['zip_bytes']))
    d=w/best['tag']
    run('ditto','-x','-k',d/(NAME+'.zip'),w/'extracted')
    app=w/'extracted'/APP
    verify(app,raw)
    if sha(app/EXE)!=best['binary_sha256'] or sources!={i:sha(i) for i in INPUTS}:
        raise ValueError('stale or mismatched release')
    result=dict(best,inputs_sha256=sources,shader_sha256=digest(raw),shader_bytes=len(raw),
                tokens_sha256=tok,synth_object_sha256=sha(w/'synth.o'),synth_flags=FLAGS,
                budget=4096,within_budget=best['binary_bytes']<=4096,over_bytes=max(0,best['binary_bytes']-4096),
                compiler=run(*CLANG,'--version').decode().splitlines()[0])
    (d/'build.json').write_text(json.dumps(result,indent=2)+'\n')
    (w/'trials.json').write_text(json.dumps(dict(inputs=sources,trials=records,selected=best['tag']),indent=2)+'\n')
    if not args.check_only:
        out=Path('dist')
        out.mkdir(exist_ok=True)
        target=out/APP
        if target.exists() and {str(p.relative_to(target)) for p in target.rglob('*') if p.is_file()} - {
                str(EXE),'Contents/Info.plist','Contents/_CodeSignature/CodeResources','.DS_Store'}:
            raise ValueError('unexpected files in destination')
        # Replace each generated file using a fresh inode for the new signature.
        for rel in (Path('Contents/Info.plist'),Path('Contents/_CodeSignature/CodeResources'),EXE):
            dst=target/rel
            dst.parent.mkdir(exist_ok=True,parents=True)
            os.replace(app/rel,dst)
        verify(target,raw)
        for name in (NAME+'.zip','build.json'): shutil.copyfile(d/name,out/name)
        if args.compare:
            Path('reports').mkdir(exist_ok=True)
            shutil.copyfile(w/'trials.json','reports/trials.json')
    print('selected',best['tag'],best['binary_bytes'],'/ 4096',best['binary_sha256'],flush=True)

if __name__=='__main__': main()
