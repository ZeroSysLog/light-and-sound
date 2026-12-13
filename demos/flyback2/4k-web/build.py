#!/usr/bin/env python3
"""Build and verify a single self-contained macOS executable intro."""
import hashlib, gzip, json, lzma, os, re, subprocess, sys, zipfile
from pathlib import Path

os.chdir(Path(__file__).resolve().parent)
B, D = Path("build"), Path("dist")
for d in (B,D):
    d.mkdir(exist_ok=True)
terser = Path("node_modules/.bin/terser")
if not terser.exists():
    sys.exit("Run npm ci --ignore-scripts first.")
def sha(data):
    return hashlib.sha256(data).hexdigest()

def shader(name, ext):
    src = Path('scene.'+ext).read_text()
    header, src = src.split('\n',1)
    src = re.sub(r'//[^\n]*','',src)
    src = re.sub(r'\s+', ' ',src.strip())
    src = re.sub(r'\s*([(){}\[\];,?:*/><=!+\-])\s*',r'\1',src)
    src = header+'\n'+src
    (B / (name+'.glsl')).write_text(src)
    return src

def page():
    code = Path('player.html').read_text()
    pre, js = code.split('<script>')
    pre = pre.replace('\n','')
    js = js.split('</script>')[0].replace('SCORE',Path('score.js').read_text())
    js = js.replace('VERTEX',shader('vertex','vert')).replace('FRAGMENT',shader('fragment','frag'))
    js = subprocess.run([str(terser), '-c', '-m'],input=js,text=True,stdout=subprocess.PIPE,check=True).stdout.strip()
    (B/'player.js').write_text(js)
    return (pre+'<script>'+js+'</script>').encode()

def pack(codec,data):
    if codec=='gzip':
        body=gzip.compress(data,compresslevel=9,mtime=0)
        cmd='gzip -dc'
    else:
        body=lzma.compress(data,format=lzma.FORMAT_XZ, check=lzma.CHECK_NONE,
                           filters=[dict(id=lzma.FILTER_LZMA2,preset=9|lzma.PRESET_EXTREME,dict_size=65536, pb=0)])
        cmd='compression_tool -decode -a lzma'
    header=('''#!/bin/sh
set -e
PATH=/usr/bin:/bin
unpack(){ tail -n+11 "$0"|'''+cmd+'''; }
if [ "$1" = - ];then unpack;exit;fi
d=$(mktemp -d)
f=$d/FLYBACK2.html
unpack >"$f"
open "$f"
exit
''').encode()
    assert header.count(b'\n')==10
    return header+body

data=page()
(B/'FLYBACK2.html').write_bytes(data)
variants = {k:pack(k,data) for k in ('gzip','xz')}
codec = min(variants,key=lambda k:len(variants[k]))
exe=variants[codec]
print('HTML',len(data),'executable', {k:len(v) for k,v in variants.items()}, 'selected',codec)
file=B/'FLYBACK2.command'
file.write_bytes(exe)
file.chmod(0o755)
# Decode using the executable itself from another working directory.
def check(path):
    decoded = subprocess.check_output([str(path.resolve()),'-'],cwd=D)
    if decoded!=data: raise ValueError('shell unpack differs')
check(file)
if len(exe)>4096:
    sys.exit('Over 4096 bytes. Candidate in build/ only.')
file=D/file.name
file.write_bytes(exe)
file.chmod(0o755)
check(file)
# Store the file unchanged. The extra archive is only for preserving the mode in transit.
archive = D/'FLYBACK2-4K.zip'
member = zipfile.ZipInfo(file.name)
member.create_system = 3
member.external_attr = 0o100755 << 16
with zipfile.ZipFile(archive,'w') as z:
    z.writestr(member,exe)
with zipfile.ZipFile(archive) as z:
    assert z.namelist()==[file.name] and z.read(file.name)==exe
report=dict(zip=dict(bytes=archive.stat().st_size,sha256=sha(archive.read_bytes())),
        bytes=len(exe),limit=4096,sha256=sha(exe),codec=codec,verified_stdout=True,
        alternatives={k:dict(bytes=len(v),sha256=sha(v))for k,v in variants.items()},
        inputs={p:sha(Path(p).read_bytes()) for p in ['scene.vert','scene.frag','player.html','score.js','build.py','package-lock.json']},
        html=dict(bytes=len(data),sha256=sha(data)),
        tools=dict(terser=subprocess.check_output([str(terser),'--version'],text=True).strip(),python=sys.version.split()[0]))
(D/'build.json').write_text(json.dumps(report,indent=2)+'\n')
print(file,len(exe),sha(exe))
