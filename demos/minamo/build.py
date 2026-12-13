#!/usr/bin/env python3
"""Build MINAMO for arm64. Only verified, signed ZIPs at or below 8 KiB reach dist/."""

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile
import zlib
import sys


ROOT = Path(__file__).resolve().parent
LIMIT = 8192
VERSION = "1.0"
APP = "MINAMO.app"
EXE = "MacOS/MINAMO"
CLANG = ["xcrun", "--sdk", "macosx", "clang"]
FRAMEWORKS = ["Cocoa", "Metal", "QuartzCore", "AudioToolbox", "CoreAudio"]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def snapshot(work):
    src = work / "src"
    src.mkdir()
    inputs = [ROOT / "build.py", *(ROOT / "src" / n for n in
              ("main.m", "scene.metal")), *sorted((ROOT / "src").glob("*.h"))]
    hashes = {}
    for path in inputs:
        data = path.read_bytes()
        name = path.relative_to(ROOT)
        (work / name).write_bytes(data)
        hashes[str(name)] = sha(data)
    return hashes


def compact(source):
    # Preserve directive boundaries and validate the expanded tokens in embed().
    if "/*" in source or "\\" + "\n" in source:
        return source
    lines = []
    for line in source.splitlines():
        if not line.lstrip().startswith("#") and '"' not in line and "'" not in line:
            line = line.split("//", 1)[0].strip()
            line = re.sub(r"\s*([(){};,\[\]=*/<>])\s*", r"\1", line)
            line = re.sub(r"[ \t]+", " ", line)
        lines.append(line)
    joined = "\n".join(line for line in lines if line.strip()) + "\n"
    # Newlines next to punctuation can be discarded away from preprocessor lines.
    return re.sub(r"^(?!#)(.*[;{}+,])\n(?!#)", r"\1", joined, flags=re.MULTILINE)


def shader_tokens(path, work, metal):
    # No Metal SDK or device is involved in this preprocessor equivalence check.
    result = subprocess.run([*CLANG, "-x", "c++", "-nostdinc", "-I", work,
                             "-D__METAL_VERSION__=" + str(metal), "-fsyntax-only",
                             "-Xclang", "-dump-tokens", path],
                            stderr=subprocess.PIPE, check=True, text=True)
    lines = result.stderr.splitlines()
    if not lines or not lines[-1].startswith("eof ''") or any("Loc=<" not in line for line in lines):
        raise RuntimeError(f"Unexpected preprocessor output for {path}")
    return sha("\n".join(line.split("\t", 1)[0] for line in lines).encode())


def embed(work, profile):
    original = work / "src/scene.metal"
    packed = work / "scene.packed.metal"
    source = original.read_text()
    shader = source if profile == "plain" else compact(source)
    packed.write_text(shader)
    (work / "metal_stdlib").touch()
    tokens = {}
    for version in (320, 400):
        tokens[version] = shader_tokens(original, work, version)
        if tokens[version] != shader_tokens(packed, work, version):
            raise RuntimeError("Shader compaction changed preprocessor tokens")
    literal = "\n".join(json.dumps(line) for line in shader.splitlines(keepends=True))
    (work / "scene.inc").write_text(f"static NSString *const shader_string = @{literal};\n")
    return {"bytes": len(shader.encode()), "sha256": sha(shader.encode()),
            "clang_tokens_sha256": tokens}


FLAGS = ["-arch", "arm64", "-mmacosx-version-min=15.0", "-Oz", "-ffast-math",
         "-fno-objc-arc", "-fno-stack-protector", "-fno-math-errno",
         "-Wl,-dead_strip,-no_function_starts,-dead_strip_dylibs,-no_exported_symbols",
         "-Wl,-no_implicit_dylibs,-no_objc_relative_method_lists", "-fomit-frame-pointer",
         "-fno-unwind-tables", "-fno-asynchronous-unwind-tables", "-fno-objc-exceptions",
         "-Wl,-no_data_const"]


def compile_app(work, flags):
    contents = work / APP / "Contents"
    (contents / EXE).parent.mkdir(parents=True)
    # OpenStep property list. All values are strings.
    plist = contents / "Info.plist"
    plist.write_bytes(b'{CFBundleExecutable=MINAMO;CFBundleIdentifier=local.minamo;'
                      b'CFBundlePackageType=APPL;CFBundleVersion="1";}')
    subprocess.run(["plutil", "-lint", "-s", plist], check=True)
    subprocess.run([*CLANG, *flags, "-I", work, work / "src/main.m", "-o", contents / EXE,
                    *(arg for name in FRAMEWORKS for arg in ("-framework", name))], check=True)
    subprocess.run(["strip", "-x", contents / EXE], check=True)
    subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", work / APP], check=True)


zopfli = None
if sys.version_info >= (3, 10):
    sys.path.insert(0, str(ROOT / "build/pack-zopfli"))
    try:
        import zopfli.zlib
    except ImportError:
        zopfli = None


class Zopfli:
    def __init__(self, iterations):
        self.iterations = iterations

    def compress(self, data):
        # ZIP uses bare DEFLATE, without the zlib header or Adler-32 trailer.
        return zopfli.zlib.compress(data, numiterations=self.iterations)[2:-4]

    def flush(self):
        return b""


class Deflater:
    # Refresh Huffman tables at probable Mach-O data boundaries. Preserve the dictionary.
    boundaries = re.compile(rb"\0{64,}|}\n+\0|(?=#include|\xfa\xde\x0c\xc0)")

    def __init__(self, memory, split):
        self.stream = zlib.compressobj(9, zlib.DEFLATED, -15, memory)
        self.split = split

    def compress(self, data):
        start = 0
        output = bytearray()
        if self.split:
            for match in self.boundaries.finditer(data):
                end = match.end()
                if end > start:
                    output.extend(self.stream.compress(data[start:end]))
                    output.extend(self.stream.flush(zlib.Z_BLOCK))
                    start = end
        return bytes(output) + self.stream.compress(data[start:])

    def flush(self):
        return self.stream.flush()


def package(work, extra, deep=False):
    names = ["Info.plist", EXE, "_CodeSignature/CodeResources"]
    files = {f"{APP}/Contents/{name}": (work / APP / "Contents" / name).read_bytes() for name in names}
    path = work / "trial.zip"
    best = work / "MINAMO.zip"
    trials = []
    selected = None
    # Iterating the LZ77 cost model longer can change block boundaries for
    # the worse. Compare the complete ZIP, even at low iteration counts.
    passes = [5, 15, 2, 8, 25, 50, 80] if deep else [5, 15, 50]
    for memory in [8, 5, 6, 7, 9] + ([-n for n in passes] if extra and zopfli else []):
        for split in ((False, True) if memory > 0 else (True,)):
            with zipfile.ZipFile(path, "w") as archive:
                for name, data in files.items():
                    entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
                    entry.create_system = 3
                    executable = name.endswith(EXE)
                    entry.external_attr = (0o100755 if executable else 0o100644) << 16
                    if executable or memory < 0:
                        entry.compress_type = zipfile.ZIP_DEFLATED
                        with archive.open(entry, "w") as member:
                            # CPython's ZIP writer computes CRC, sizes and headers. Its
                            # public API doesn't expose memLevel or Z_BLOCK controls.
                            if not hasattr(member, "_compressor"):
                                raise RuntimeError("A CPython zipfile writer is required")
                            member._compressor = Deflater(memory, split) if memory > 0 else Zopfli(-memory)
                            member.write(data)
                    else:
                        archive.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
            with zipfile.ZipFile(path) as archive:
                if any(archive.read(name) != data for name, data in files.items()):
                    raise RuntimeError("ZIP member round-trip mismatch")
                sizes = {entry.filename: entry.compress_size for entry in archive.infolist()}
            data = path.read_bytes()
            trial = {"deflater": "zlib" if memory > 0 else "zopfli",
                     "memLevel": memory if memory > 0 else None,
                     "iterations": -memory if memory < 0 else None,
                     "split_blocks": split, "zip_bytes": len(data),
                     "zip_sha256": sha(data), "compressed_bytes": sizes}
            trials.append(trial)
            if selected is None or len(data) < selected["zip_bytes"]:
                selected = trial
                best.write_bytes(data)
    return {"trials": trials, "selected": selected,
            "members": {n: {"bytes": len(d), "sha256": sha(d)} for n, d in files.items()}}


def verify(work, package):
    unpacked = work / "unpacked"
    subprocess.run(["ditto", "-x", "-k", work / "MINAMO.zip", unpacked], check=True)
    subprocess.run(["codesign", "--verify", "--strict", unpacked / APP], check=True)
    binary = unpacked / APP / "Contents" / EXE
    uuid = output("xcrun", "dwarfdump", "--uuid", binary)
    version = output(binary, "--version")
    if "(arm64)" not in uuid or version != f"MINAMO {VERSION}":
        raise RuntimeError(f"Unexpected launch result or UUID: {version!r}, {uuid!r}")
    for name, info in package["members"].items():
        if sha((unpacked / name).read_bytes()) != info["sha256"]:
            raise RuntimeError(f"Extracted member mismatch: {name}")
    if (work / "scene.packed.metal").read_bytes() + b"\0" not in binary.read_bytes():
        raise RuntimeError("Packed Metal source absent from extracted executable")
    return {"uuid": uuid.split()[1], "version": version, "strict_signature": True,
            "extracted_members_match": True, "embedded_metal_matches": True}


def build(args):
    work = Path(tempfile.mkdtemp(prefix=f"pack-{args.profile}-", dir=ROOT / "build"))
    report = {"work": str(work.relative_to(ROOT)), "profile": args.profile, "limit": LIMIT,
              "inputs_sha256": snapshot(work), "flags": FLAGS + args.flag,
              "compiler": output(*CLANG, "--version").splitlines()[0],
              "sdk": output("xcrun", "--sdk", "macosx", "--show-sdk-version"),
              "zlib": zlib.ZLIB_RUNTIME_VERSION}
    report["shader"] = embed(work, args.profile)
    report["zopfli"] = zopfli.__version__ if zopfli and not args.fast else None
    compile_app(work, report["flags"])
    report.update(package(work, not args.fast, args.deep))
    report["verified"] = verify(work, report)
    selected = report["selected"]
    size, digest = selected["zip_bytes"], selected["zip_sha256"]
    summary = json.dumps(report, indent=2) + "\n"
    (work / "pack.json").write_text(summary)
    print(f'{work / "pack.json"}\n{size:,} / {LIMIT:,} bytes  SHA-256 {digest}')
    if size > LIMIT and not args.check_only:
        raise SystemExit(f"Exceeds 8 KiB by {size - LIMIT:,} bytes. Distribution unchanged.")
    if args.expect_sha256 and args.expect_sha256 != digest:
        raise SystemExit("Unexpected ZIP digest. Distribution unchanged.")
    if any(sha((ROOT / n).read_bytes()) != h for n, h in report["inputs_sha256"].items()):
        raise SystemExit("Inputs changed while building. Distribution unchanged.")
    if not args.check_only:
        dist = ROOT / "dist"
        dist.mkdir(exist_ok=True)
        (work / "publish.zip").write_bytes((work / "MINAMO.zip").read_bytes())
        os.replace(work / "publish.zip", dist / "MINAMO.zip")
        (work / "publish.json").write_text(summary)
        os.replace(work / "publish.json", ROOT / "build/pack.json")
        print(dist / "MINAMO.zip")


if __name__ == "__main__":
    # Finder and Apple's shell may start with the Command Line Tools Python.
    # Use a newer installed interpreter for the local optional Zopfli wheel.
    if sys.version_info < (3,10) and (ROOT/"build/pack-zopfli/zopfli").exists():
        brew = "/opt/homebrew/bin/python3"
        if Path(brew).is_file() and not os.path.samefile(brew, sys.executable):
            os.execv(brew,[brew,str(ROOT/"build.py"),*sys.argv[1:]])
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-only", action="store_true", help="keep all outputs in a new build subfolder")
    parser.add_argument("--profile", choices=("release", "plain"), default="release")
    depth = parser.add_mutually_exclusive_group()
    depth.add_argument("--fast", action="store_true", help="skip optional Zopfli")
    depth.add_argument("--deep", action="store_true", help="test more Zopfli iteration counts")
    parser.add_argument("--flag", action="append", default=[], help="extra clang option, e.g. --flag=-flto")
    parser.add_argument("--expect-sha256", help="require this exact ZIP hash before updating dist")
    args = parser.parse_args()
    (ROOT / "build").mkdir(exist_ok=True)
    with (ROOT / "build/pack.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        build(args)
