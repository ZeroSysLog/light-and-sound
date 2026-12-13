#!/usr/bin/env python3
"""Build, sign, verify and unpack the self-contained FLYBACK II REAL player."""

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import zipfile
import zlib


ROOT = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
VERSION = "2.2.0"
NAME = "FLYBACK2-REAL"
APP = NAME + ".app"
EXE = "MacOS/" + NAME
ZIP = NAME + ".zip"
IDENTIFIER = "local.flyback2.real.atmosphere"
MEMBERS = ("Info.plist", EXE, "_CodeSignature/CodeResources", "Resources/Flight.icns")
CLANG = ["xcrun", "--sdk", "macosx", "clang"]
FRAMEWORKS = ["AppKit", "AudioToolbox", "CoreAudio", "Metal", "QuartzCore", "CoreVideo", "CoreGraphics"]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def snapshot(work):
    src = work / "src"
    src.mkdir()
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


def embed(work):
    shader = (work / "src/scene.metal").read_bytes()
    literal = "\n".join(json.dumps(line, ensure_ascii=False)
                        for line in shader.decode().splitlines(keepends=True))
    (work / "scene.inc").write_text(f"static const char shader_source[] =\n{literal};\n")
    return {"bytes": len(shader), "sha256": sha(shader)}


def compiler_flags(profile="plain"):
    if profile != "plain":
        raise ValueError("This edition embeds the unmodified shader")
    common = ["-arch", "arm64", "-mmacosx-version-min=15.0", "-fno-math-errno"]
    c = common + ["-std=c11"]
    return {"host": common + ["-O2", "-fobjc-arc"],
            "score": c + ["-O2", "-fno-inline-functions"],
            "flight": c + ["-O2"]}


def compile_app(work, flags):
    contents = work / APP / "Contents"
    (contents / EXE).parent.mkdir(parents=True)
    plist = {
        "CFBundleExecutable": NAME, "CFBundleName": "FLYBACK II REAL 2.2",
        "CFBundleDisplayName": "FLYBACK II REAL 2.2",
        "CFBundleIdentifier": IDENTIFIER, "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": VERSION, "CFBundleVersion": "1",
        "LSMinimumSystemVersion": "15.0", "NSHighResolutionCapable": True,
    }
    (contents / "Resources").mkdir()
    subprocess.run([sys.executable, work / "tools/pack_icon.py", contents / "Resources/Flight.icns"], check=True)
    plist["CFBundleIconFile"] = "Flight.icns"
    (contents / "Info.plist").write_bytes(plistlib.dumps(plist))
    objects = {}
    for stem in ("score", "flight"):
        obj = work / f"{stem}.o"
        subprocess.run([*CLANG, *flags[stem], "-Wall", "-Wextra", "-c",
                        work / f"src/{stem}.c", "-o", obj], check=True)
        objects[stem] = {"path": str(obj.relative_to(ROOT)), "sha256": sha(obj.read_bytes())}
    subprocess.run([*CLANG, *flags["host"], "-Wall", "-Wextra", "-I", work, work / "src/main.m",
                    work / "score.o", work / "flight.o", "-Wl,-dead_strip", "-o", contents / EXE,
                    *(arg for name in FRAMEWORKS for arg in ("-framework", name))], check=True)
    subprocess.run(["strip", "-x", contents / EXE], check=True)
    subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", work / APP], check=True)
    return objects


def package(work):
    files = {f"{APP}/Contents/{n}": (work / APP / "Contents" / n).read_bytes() for n in MEMBERS}
    with zipfile.ZipFile(work / ZIP, "w") as archive:
        for name, data in files.items():
            entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = (0o100755 if name.endswith(EXE) else 0o100644) << 16
            archive.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
    data = (work / ZIP).read_bytes()
    return {"selected": {"zip_bytes": len(data), "zip_sha256": sha(data)},
            "members": {n: {"bytes": len(d), "sha256": sha(d)} for n, d in files.items()}}


def extract(archive, unpacked, manifest):
    with zipfile.ZipFile(archive) as bundle:
        expected = {f"{APP}/Contents/{n}" for n in MEMBERS}
        if set(bundle.namelist()) != expected or len(bundle.namelist()) != len(expected):
            raise ValueError("Unexpected ZIP members")
    subprocess.run(["ditto", "-x", "-k", archive, unpacked], check=True)
    for name in expected:
        if sha((unpacked / name).read_bytes()) != manifest["members"][name]["sha256"]:
            raise ValueError(f"Extracted member mismatch: {name}")
    subprocess.run(["codesign", "--verify", "--strict", unpacked / APP], check=True)
    info = plistlib.loads((unpacked / APP / "Contents/Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != IDENTIFIER or info["CFBundleExecutable"] != NAME:
        raise ValueError("Unexpected application identity")
    return unpacked / APP / "Contents" / EXE


def verify(work, package):
    binary = extract(work / ZIP, work / "unpacked", package)
    uuid = output("xcrun", "dwarfdump", "--uuid", binary)
    version = output(binary, "--version")
    if "(arm64)" not in uuid or version != f"{NAME} {VERSION}":
        raise RuntimeError(f"Unexpected launch result or UUID: {version!r}, {uuid!r}")
    if (work / "src/scene.metal").read_bytes() + b"\0" not in binary.read_bytes():
        raise RuntimeError("Packed Metal source absent from extracted executable")
    return {"uuid": uuid.split()[1], "version": version, "strict_signature": True,
            "extracted_members_match": True, "embedded_metal_matches": True}


def build(args):
    work = Path(tempfile.mkdtemp(prefix="pack-", dir=ROOT / "build"))
    report = {"work": str(work.relative_to(ROOT)), "profile": "plain",
              "inputs_sha256": snapshot(work), "flags": compiler_flags(),
              "compiler": output(*CLANG, "--version").splitlines()[0],
              "sdk": output("xcrun", "--sdk", "macosx", "--show-sdk-version"),
              "zlib": zlib.ZLIB_RUNTIME_VERSION}
    report["shader"] = embed(work)
    report["objects"] = compile_app(work, report["flags"])
    report.update(package(work))
    report["verified"] = verify(work, report)
    selected = report["selected"]
    size, digest = selected["zip_bytes"], selected["zip_sha256"]
    summary = json.dumps(report, indent=2) + "\n"
    (work / "pack.json").write_text(summary)
    print(f'{work / "pack.json"}\n{size:,} bytes  SHA-256 {digest}')
    if args.expect_sha256 and args.expect_sha256 != digest:
        raise SystemExit("Unexpected ZIP digest. Distribution unchanged.")
    if any(sha((ROOT / n).read_bytes()) != h for n, h in report["inputs_sha256"].items()):
        raise SystemExit("Inputs changed while building. Distribution unchanged.")
    if not args.check_only:
        dist = ROOT / "dist"
        dist.mkdir(exist_ok=True)
        reports = ROOT / "reports"
        reports.mkdir(exist_ok=True)
        # Re-extract and validate the staged ZIP in place. Moving a previously
        # launched bundle between folders can fail under macOS app management.
        extract(work / ZIP, dist, report)
        (work / "publish.zip").write_bytes((work / ZIP).read_bytes())
        os.replace(work / "publish.zip", dist / ZIP)
        for destination in (ROOT / "build/pack.json", reports / "release.json"):
            (work / "publish.json").write_text(summary)
            os.replace(work / "publish.json", destination)
        print(dist / ZIP, dist / APP, sep="\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-only", action="store_true", help="keep all outputs in a new build subfolder")
    parser.add_argument("--expect-sha256", help="require this exact ZIP hash before updating dist")
    args = parser.parse_args()
    (ROOT / "build").mkdir(exist_ok=True)
    with (ROOT / "build/pack.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        build(args)
