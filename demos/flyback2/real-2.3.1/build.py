#!/usr/bin/env python3
"""Build the signed 1080p120 REAL player twice. Compare complete ZIPs, then publish locally."""

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import zipfile
import zlib

ROOT = Path(__file__).resolve().parent
VERSION = "2.3.1"
NAME = "FLYBACK2-REAL"
APP, EXE, ZIP = NAME + ".app", "MacOS/" + NAME, NAME + ".zip"
CLANG = ["xcrun", "--sdk", "macosx", "clang"]
FRAMEWORKS = ["AppKit", "AudioToolbox", "CoreAudio", "Metal", "QuartzCore", "CoreVideo", "CoreGraphics"]
PROFILES = ("O2", "Os", "Oz")


def sha(data):
    return hashlib.sha256(data).hexdigest()


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def snapshot(work):
    (work / "src").mkdir()
    (work / "tools").mkdir()
    inputs = [ROOT / "build.py", ROOT / "tools/pack_icon.py", *(ROOT / "src" / n for n in
              ("main.m", "score.c", "flight.c", "scene.metal")), *sorted((ROOT / "src").glob("*.h"))]
    hashes = {}
    for path in inputs:
        data = path.read_bytes()
        name = path.relative_to(ROOT)
        (work / name).write_bytes(data)
        hashes[str(name)] = sha(data)
    return hashes


def compact(shader: bytes) -> bytes:
    """Keep line numbers and directives. Current MSL has no block comments or continuations."""
    if b"/*" in shader or b"\\\n" in shader:
        raise ValueError("Review shader compaction for block comments or line continuations")
    lines = []
    for line in shader.split(b"\n"):
        code = line.partition(b"//")[0]
        # Never cut into a quoted literal.
        lines.append((line if b'"' in code or b"'" in code else code).strip())
    return short_names(b"\n".join(lines))


# Only source-defined identifiers in this edition. Keep Metal names, shader entry
# points, attributes and swizzles intact. Newly introduced names pass through.
SHORTENABLE = set(b"""
rnd square gate repeatLine blur noise2 Hit kind surface inv center extent stop start floors dir
band above pos across side gap eye axis closest tangent front large tuft tips radius normal dst
box mask within limit nearQuay groupHit choose shore bay estuary inlet landmark ledge plant Shape
Builder items count City index emit flags endGroup beginGroup coolingUnit unit Target district
cell quayGroup buildingGroup roofGroup bank north east corner lane base line grove root foot deck
zone quay style podium mid setback margin overhang end facade span pier cap top run post city
counter shape referenceRay steps enter way edge lotBox uncertain diff off random farD eps middle
intersectLot list castRay redo toSun DayMap depthAt sunVisible field beam sat fifth turn
cloudShape lattice vapor eddy airLight scatter windCoord cloudBase lightThroughCloud optical
cloudBank detailed jitter sunward high veil stepLen nearD extinction inscatter rim cloudAmbient
solar along dist envelope rho sunDensity thickness light shade opacity clarity fold reliefMap
weathering range coast slope skyline haze dip altitude sea facing shoreward ocean wisps humidity
scan prevD bound height occlusion sun rough crest rock terrain valley fog depth air mountains sky
time blue horizon layer mist distance column trans marineLayer delta total lit glow flake low
density weight fill sunlight ambient courtyard visibility occluder halfWidth grid row col
reflected seed direct mullion shine pane lamp concrete scale broad wear pores roof offset toEdge
lip joints chips age louver fan grill ring hub vents strip ducts glint bridge foliage crown leaf
forward tint rust plate bolts rib flange face grain streak stone seam girder stripe architecture
cosine slat tower loft bays block look sunXY cone horizontal vertical fillet course
distanceToCorner glass brick slab courseJoint veneer flute anodized relief stains ageing
insetDepth insetUV bounds clearX clearY reveal sideLit sill bounce nearDetail sunHit sunMask trim
underside rate wallDist rear hit room progress ceiling blinds blind furniture inside tubes shades
interior bulbs roomLight blindsDown fresnel env wobble spec reflection gasket grime seal inset fin
spandrel color drain frame gilding strips wallLight plinth storefront warm bars ground water path
stripes stonePaving paving fading albedo park flow swell oceanSlope chop wind wave ripple drift
swell0 swell1 ripples shortWaves detail glancing aligned remote softSky body strokeDist letters
wordmark alpha logo two shafts gain picture size seaWeight waterRange exposure vignette scene
spread luma sdr peak extra ScreenVertex
""".split())


def short_names(source):
    identifier = re.compile(rb"\b[a-zA-Z_]\w*")
    if b'"' in source or b"'" in source or source.count(b"#") != 1 or not source.startswith(b"#include <metal_stdlib>"):
        raise ValueError("Review MSL identifier compression for directives or literals")
    names = dict.fromkeys(identifier.findall(source))
    # Give each identifier one unique, unused token. No two-character
    # keywords, standard macros, or existing occurrences are candidates.
    pool = (bytes((x,y)) for x in range(97,123) for y in range(97,123))
    free = (s for s in pool if s not in names and s not in (b"do",b"if",b"or"))
    mapping = dict(zip((s for s in names if s in SHORTENABLE), free))
    reverse = {v:k for k,v in mapping.items()}
    packed = identifier.sub(lambda m: mapping.get(m[0],m[0]), source)
    if identifier.sub(lambda m: reverse.get(m[0],m[0]), packed) != source:
        raise ValueError("MSL token round-trip failed")
    return packed


def compiler_flags(profile="O2"):
    if profile not in PROFILES:
        raise ValueError(profile)
    common = ["-arch", "arm64", "-mmacosx-version-min=15.0", "-fno-math-errno"]
    c = common + ["-std=c11"]
    return {"host": common + ["-" + profile, "-fobjc-arc"],
            "score": c + ["-O2", "-fno-inline-functions"], "flight": c + ["-O2"]}


def prepare(work):
    meta = dict(work=str(work.relative_to(ROOT)), inputs_sha256=snapshot(work), objects={},
                compiler=output(*CLANG, "--version").splitlines()[0],
                sdk=output("xcrun", "--sdk", "macosx", "--show-sdk-version"),
                zlib=zlib.ZLIB_RUNTIME_VERSION)
    subprocess.run([sys.executable, "-B", work / "tools/pack_icon.py", work / "Flight.icns"], check=True)
    for stem in ("score", "flight"):
        obj = work / f"{stem}.o"
        subprocess.run([*CLANG, *compiler_flags()[stem], "-Wall", "-Wextra", "-c",
                        work / f"src/{stem}.c", "-o", obj], check=True)
        meta["objects"][stem] = dict(path=str(obj.relative_to(ROOT)), sha256=sha(obj.read_bytes()))
    return meta


def compile_app(work, folder, name, flags):
    app = folder / (name + ".app")
    contents = app / "Contents"
    binary = contents / "MacOS" / name
    binary.parent.mkdir(parents=True)
    title = "FLYBACK II REAL 2.3"
    info = {
        "CFBundleExecutable": name, "CFBundleName": title, "CFBundleDisplayName": title,
        "CFBundleIdentifier": "local.flyback2.real.pressure",
        "CFBundlePackageType": "APPL", "CFBundleIconFile": "Flight.icns",
        "CFBundleShortVersionString": VERSION, "CFBundleVersion": "1",
        "LSMinimumSystemVersion": "15.0", "NSHighResolutionCapable": True,
    }
    (contents / "Resources").mkdir()
    (contents / "Resources/Flight.icns").write_bytes((work / "Flight.icns").read_bytes())
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    subprocess.run([*CLANG, *flags["host"], "-Wall", "-Wextra", "-I", folder.parent, work / "src/main.m",
                    work / "score.o", work / "flight.o", "-Wl,-dead_strip", "-o", binary,
                    *(arg for name in FRAMEWORKS for arg in ("-framework", name))], check=True)
    subprocess.run(["strip", "-x", binary], check=True)
    subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", app], check=True)
    return {f"{app.name}/Contents/{n}": (contents / n).read_bytes() for n in
            ("Info.plist", "MacOS/" + name, "_CodeSignature/CodeResources", "Resources/Flight.icns")}


class ExecutableDeflater:
    """RUNOUT's block boundaries for padding, shader strings and signature."""
    boundaries = re.compile(rb"\x00{64,}|}\n+\x00|(?=#include|\xfa\xde\x0c\xc0)")

    def __init__(self, mem):
        self.stream = zlib.compressobj(9, zlib.DEFLATED, -15, mem)

    def compress(self, data):
        out = bytearray()
        start = 0
        for match in self.boundaries.finditer(data):
            end = match.end()
            if end > start:
                out.extend(self.stream.compress(data[start:end]))
                out.extend(self.stream.flush(zlib.Z_BLOCK))
                start = end
        out.extend(self.stream.compress(data[start:]))
        return bytes(out)

    def flush(self):
        return self.stream.flush()


def package(path, files, block_mem):
    with zipfile.ZipFile(path, "w") as archive:
        for name, data in files.items():
            exe = "/MacOS/" in name
            entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = (0o100755 if exe else 0o100644) << 16
            if exe and block_mem:
                entry.compress_type = zipfile.ZIP_DEFLATED
                with archive.open(entry, "w") as member:
                    # zipfile's public level setting cannot choose block boundaries.
                    if not hasattr(member, "_compressor"):
                        return None
                    member._compressor = ExecutableDeflater(block_mem)
                    member.write(data)
            else:
                archive.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    with zipfile.ZipFile(path) as archive:
        if any(archive.read(n) != d for n, d in files.items()):
            raise ValueError("Lossless ZIP check failed")
        packed = next(e.compress_size for e in archive.infolist() if "/MacOS/" in e.filename)
    data = path.read_bytes()
    return dict(zip_bytes=len(data), zip_sha256=sha(data), compressed_executable_bytes=packed)


def extract(archive, unpacked, manifest):
    name = manifest.get("name", NAME)
    app = unpacked / (name + ".app")
    with zipfile.ZipFile(archive) as bundle:
        expected = {f"{app.name}/Contents/{n}" for n in
                    ("Info.plist", "MacOS/" + name, "_CodeSignature/CodeResources", "Resources/Flight.icns")}
        if set(bundle.namelist()) != expected or len(bundle.namelist()) != len(expected):
            raise ValueError("Unexpected ZIP members")
    subprocess.run(["ditto", "-x", "-k", archive, unpacked], check=True)
    for key in expected:
        if sha((unpacked / key).read_bytes()) != manifest["members"][key]["sha256"]:
            raise ValueError(f"Extracted member mismatch: {key}")
    subprocess.run(["codesign", "--verify", "--strict", app], check=True)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != "local.flyback2.real.pressure" or info["CFBundleExecutable"] != name:
        raise ValueError("Unexpected application identity")
    return app / "Contents/MacOS" / name


def build(work):
    meta = prepare(work)
    name, units = NAME, 120
    folder = work / "release"
    folder.mkdir()
    shader = compact((work / "src/scene.metal").read_bytes())
    literal = "\n".join(json.dumps(line, ensure_ascii=False)
                        for line in shader.decode().splitlines(keepends=True))
    (folder / "scene.inc").write_text(f'#define PLAYER_UNITS {units}\n#define PLAYER_VERSION "{name} {VERSION}"\n'
                                      f'static const char shader_source[] =\n{literal};\n')
    report = dict(meta, name=name, width=units*16, height=units*9, candidates=[],
                  shader=dict(bytes=len(shader), sha256=sha(shader)))
    archive = work / (name + ".zip")
    for profile in PROFILES:
        flags = compiler_flags(profile)
        files = compile_app(work, folder / profile, name, flags)
        binary = files[f"{name}.app/Contents/MacOS/{name}"]
        for mem in (None, 5, 6, 7, 8, 9):
            method = f"block{mem}" if mem else "default"
            path = folder / profile / (method + ".zip")
            packed = package(path, files, mem)
            if packed is None:
                continue
            candidate = dict(packed, host=profile, compression=method,
                             binary_sha256=sha(binary), binary_bytes=len(binary))
            report["candidates"].append(candidate)
            if "selected" not in report or candidate["zip_bytes"] < report["selected"]["zip_bytes"]:
                archive.write_bytes(path.read_bytes())
                members = {n: dict(bytes=len(d), sha256=sha(d)) for n, d in files.items()}
                report.update(profile=profile, flags=flags, selected=candidate, members=members)
    binary = extract(archive, folder / "unpacked", report)
    uuid, version = output("xcrun", "dwarfdump", "--uuid", binary), output(binary, "--version")
    if "(arm64)" not in uuid or version != f"{name} {VERSION}" or shader + b"\0" not in binary.read_bytes():
        raise RuntimeError(f"Unexpected launch result, UUID or Metal source: {version!r}, {uuid!r}")
    report["verified"] = dict(uuid=uuid.split()[1], version=version, strict_signature=True,
                              extracted_members_match=True, embedded_metal_matches=True)
    (work / "release.json").write_text(json.dumps(report, indent=2) + "\n")
    return report


def main(args):
    rounds = []
    for _ in range(2):
        work = Path(tempfile.mkdtemp(prefix="pack-", dir=ROOT / "build"))
        print(work, flush=True)
        rounds.append(build(work))
    report, other = rounds
    for key in ("inputs_sha256", "shader", "flags", "candidates", "selected", "members", "verified"):
        if report[key] != other[key]:
            raise ValueError(f"Rebuild mismatch: {key}")
    for stem, obj in report["objects"].items():
        if obj["sha256"] != other["objects"][stem]["sha256"]:
            raise ValueError(f"Rebuild mismatch: {stem}")
    report["manifests_sha256"] = {str(p): sha((ROOT / p).read_bytes()) for p in
                                  (Path(r["work"]) / "release.json" for r in rounds)}
    best = report["selected"]
    report["repeated_zip_sha256"] = other["selected"]["zip_sha256"]
    print(NAME, best["host"], best["compression"], best["zip_bytes"], best["zip_sha256"])
    if any(sha((ROOT / n).read_bytes()) != h for n, h in report["inputs_sha256"].items()):
        raise ValueError("Inputs changed while building. Distribution unchanged.")
    if args.expect_sha256 and args.expect_sha256 != best["zip_sha256"]:
        raise ValueError("Unexpected 1080p ZIP digest. Distribution unchanged.")
    work = ROOT / report["work"]
    summary = work / "verified-release.json"
    summary.write_text(json.dumps(report, indent=2) + "\n")
    if not args.check_only:
        dist = ROOT / "dist"
        dist.mkdir(exist_ok=True)
        (ROOT / "reports").mkdir(exist_ok=True)
        archive = work / ZIP
        extract(archive, dist, report)
        for src, destination in [(archive, dist / ZIP), (summary, ROOT / "reports/release.json"),
                                 (summary, ROOT / "build/pack.json")]:
            tmp = work / "publish.tmp"
            tmp.write_bytes(src.read_bytes())
            os.replace(tmp, destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-only", action="store_true", help="keep all outputs under build")
    parser.add_argument("--expect-sha256", help="require this exact 1080p ZIP hash before updating dist")
    args = parser.parse_args()
    (ROOT / "build").mkdir(exist_ok=True)
    with (ROOT / "build/pack.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        main(args)
