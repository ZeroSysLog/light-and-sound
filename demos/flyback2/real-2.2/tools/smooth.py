#!/usr/bin/env python3
"""Build the optional 720p player, or measure its actual ZIP using the silent lab."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
NAME = 'FLYBACK2-REAL-720p'
ZIP = NAME + '.zip'
DIST = ROOT / 'dist/smooth'
REPORT = ROOT / 'reports/smooth.json'
PATCHES = {
    'build.py': [
        ('NAME = "FLYBACK2-REAL"', f'NAME = "{NAME}"', 1),
        ('"local.flyback2.real.atmosphere"', '"local.flyback2.real.atmosphere.720p"', 1),
        ('"FLYBACK II REAL 2.2"', '"FLYBACK II REAL 2.2 720p"', 2)],
    'src/main.m': [
        ('backing.height/9)) : 120;', 'backing.height/9)) : 80;', 1),
        ('1080p60 SDR', '720p60 SDR', 1),
        ('FLYBACK2-REAL', NAME, 3),
        ('@"FLYBACK II REAL 2.2"', '@"FLYBACK II REAL 2.2 720p"', 2)],
    'lab.command': [('1080p SDR', '720p SDR', 1), ('1920x1080 SDR', '1280x720 SDR', 1)],
    'tools/lab.m': [('W = 1920, H = 1080', 'W = 1280, H = 720', 1)]
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def hashes(paths):
    return {str(p.relative_to(ROOT)): digest(p) for p in paths}


def require(ok, msg):
    if not ok:
        raise ValueError(msg)


def stage():
    base = ROOT / 'reports/release.json'
    original = json.loads(base.read_text())
    standard = ROOT / 'dist/FLYBACK2-REAL.zip'
    require(digest(standard) == original['selected']['zip_sha256'], '1080p ZIP mismatch')
    work = Path(tempfile.mkdtemp(prefix='smooth-', dir=ROOT/'build'))
    inputs = hashes([base, standard, ROOT/'tools/smooth.py', ROOT/'smooth.command'])
    for name in [*original['inputs_sha256'], 'tools/lab.m', 'lab.command']:
        src, dst = ROOT/name, work/name
        inputs[name] = digest(src)
        require(inputs[name] == original['inputs_sha256'].get(name, inputs[name]), name)
        text = src.read_text()
        for old, new, count in PATCHES.get(name, []):
            require(text.count(old) == count, 'Check 720p substitution in ' + name)
            text = text.replace(old, new)
        dst.parent.mkdir(exist_ok=True)
        dst.write_text(text)
    return work, inputs, original


def build(work, inputs, original):
    cmd = [sys.executable, '-B', 'build.py']
    subprocess.run(cmd, cwd=work, check=True)
    pack = work/'reports/release.json'
    release = json.loads(pack.read_text())
    sha = release['selected']['zip_sha256']
    require(release['shader'] == original['shader'], 'Shader mismatch')
    for key, obj in release['objects'].items():
        require(obj['sha256'] == original['objects'][key]['sha256'], key)
    subprocess.run([*cmd, '--check-only', '--expect-sha256', sha], cwd=work, check=True)
    first = work/release['work']/'pack.json'
    second, = [f for f in work.glob('build/pack-*/pack.json') if f != first]
    again = json.loads(second.read_text())
    for key in ['selected', 'inputs_sha256', 'verified', 'members']:
        require(release[key] == again[key], 'Rebuild mismatch ' + key)
    DIST.mkdir(exist_ok=True)
    subprocess.run(['ditto', '-x', '-k', work/'dist'/ZIP, DIST], check=True)
    subprocess.run(['codesign', '--verify', '--strict', DIST/(NAME+'.app')], check=True)
    for path, obj in release['members'].items():
        require(digest(DIST/path) == obj['sha256'], path)
    shutil.copyfile(work/'dist'/ZIP, DIST/ZIP)
    require(digest(DIST/ZIP) == sha, 'Published 720p ZIP mismatch')
    result = dict(work=str(work.relative_to(ROOT)), inputs_sha256=inputs,
                  width=1280, height=720, source_zip_sha256=original['selected']['zip_sha256'],
                  repeated_zip_sha256=again['selected']['zip_sha256'],
                  manifests_sha256=hashes([pack, second]), staged_inputs_sha256=release['inputs_sha256'])
    for key in ['selected', 'verified', 'members', 'objects', 'shader']:
        result[key] = release[key]
    for obj in result['objects'].values():
        obj['path'] = str((work/obj['path']).relative_to(ROOT))
    REPORT.write_text(json.dumps(result, indent=2)+'\n')
    print(DIST/ZIP, sha, REPORT, sep='\n')


def measure(work, inputs):
    data = json.loads(REPORT.read_text())
    require(inputs == data['inputs_sha256'], 'Rebuild the 720p package after input changes')
    require(digest(DIST/ZIP) == data['selected']['zip_sha256'], 'Unexpected 720p ZIP')
    (work/'dist').mkdir()
    (work/'reports').mkdir()
    shutil.copyfile(DIST/ZIP, work/'dist'/ZIP)
    # Restore only the metadata consumed by the standard lab. Do not compile a new app.
    pack = {key: data[key] for key in ['selected', 'members', 'objects', 'shader']}
    source = json.loads((ROOT/'reports/release.json').read_text())
    pack.update(profile=source['profile'], flags=source['flags'], inputs_sha256=data['staged_inputs_sha256'])
    (work/'reports/release.json').write_text(json.dumps(pack, indent=2)+'\n')
    code = subprocess.run([sys.executable, '-B', 'lab.command'], cwd=work).returncode
    raw, = work.glob('build/lab/*/result.json')
    result = json.loads(raw.read_text())
    result['staged_inputs_sha256'] = result['inputs_sha256']
    result['inputs_sha256'] = {**inputs, **hashes([DIST/ZIP, REPORT])}
    result['raw_report_sha256'] = hashes([raw])
    result['release_zip_sha256'] = data['selected']['zip_sha256']
    result['work'] = str(work.relative_to(ROOT))
    if not code:
        for mode in ('sdr','edr'):
            gpu = result[mode]
            require((gpu['width'],gpu['height']) == (1280,720) and len(gpu['times']) == 42, mode)
    target = ROOT/'reports/smooth-lab.json'
    target.write_text(json.dumps(result, ensure_ascii=False, indent=2)+'\n')
    print(target)
    return code


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lab', action='store_true', help='Measure the packaged 720p player without playback.')
    args = parser.parse_args()
    work, inputs, original = stage()
    if args.lab:
        sys.exit(measure(work, inputs))
    build(work, inputs, original)
