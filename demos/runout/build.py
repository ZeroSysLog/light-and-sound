#!/usr/bin/env python3
"""Build, sign and size-check the self-contained macOS release."""

import argparse
import hashlib
import json
import fcntl
import os
from pathlib import Path
import plistlib
import re
import subprocess
import zipfile
import zlib

from tools.disc_icon import make_icon

ROOT = Path(__file__).resolve().parent
LIMIT = 65_536
VERSION = "1.0.5"
RELEASE_PROFILE = "oz-o2-no-auto-inline-delta-filtered-icon"


# All scored profiles use a native synth object. The control retains the original
# cross-module LTO so any difference to the shipping baseline stays visible.
PROFILES = {"control": ("Oz", "Oz", "plain", True),
            "control-compact": ("Oz", "Oz", "compact", True)}
for host in ("Oz", "Os", "O2"):
    for score in ("Oz", "O2", "O3"):
        for layout in ("plain", "compact"):
            name = f"{host.lower()}-{score.lower()}-{layout}"
            PROFILES[name] = (host, score, layout, False)

# Follow the measured gap between the small -Oz and fast -O2 score objects.
# In this second round only the synth flags change, on the smallest first-round host.
SCORE_FLAGS = {"O2-no-auto-inline": ["-O2", "-fno-inline-functions"],
               "Os-no-auto-inline": ["-Os", "-fno-inline-functions"],
               "O2-no-unroll-vectorize": ["-O2", "-fno-unroll-loops", "-fno-vectorize",
                                         "-fno-slp-vectorize"]}
for score in ("Os", "O1", *SCORE_FLAGS):
    PROFILES[f"oz-{score.lower()}-compact"] = ("Oz", score, "compact", False)

FILTERED_ICON_PROFILES = set()
for base in ("control-compact", "oz-o1-compact", "oz-o2-no-auto-inline-compact",
             "oz-o2-no-unroll-vectorize-compact", "oz-o2-compact", "oz-o3-compact"):
    host, score, _, lto = PROFILES[base]
    prefix = base.removesuffix("-compact")
    for layout in (("compact", "delta") if base == "control-compact" else ("delta",)):
        name = f"{prefix}-{layout}-filtered-icon"
        PROFILES[name] = (host, score, layout, lto)
        FILTERED_ICON_PROFILES.add(name)
PROFILES["control-delta"] = ("Oz", "Oz", "delta", True)

CUT_TABLE = re.compile(r"(scoreCutData\[2560\] = \{)([\d,\s]+)(\};)")


def shader_text(source, compact):
    # The MSL compiler on the M5 reserves this name. A C++ preview accepts it.
    if re.search(r"\b(?:float|half|int|uint|bool)[234]?\s+coherent\b", source):
        raise ValueError("'coherent' is reserved in Metal declarations")
    if compact:
        def hex_words(match):
            words = re.findall(r"\d+", match[2])
            if len(words) != 2560 or any(int(word) > 65535 for word in words):
                raise ValueError("unexpected stereo-cut table")
            return match[1] + re.sub(r"\d+", lambda m: hex(int(m[0])), match[2]) + match[3]
        source = CUT_TABLE.sub(hex_words, source)
    # Preserve preprocessor boundaries and source line numbers. Compact only
    # ordinary code lines, and only beside delimiters which cannot form a new token.
    simple_source = not any(mark in source for mark in ('/*', 'R"', chr(92) + chr(10)))
    lines = []
    for raw in source.splitlines():
        line = raw.strip()
        if line.startswith("//"):
            line = ""
        elif (compact and simple_source and not line.startswith("#")
              and not any(mark in line for mark in ('"', "'", "//", chr(92)))):
            line = re.sub(r"[ \t]*([,;(){}])[ \t]*", r"\1", line)
        lines.append(line)
    return "\n".join(lines) + "\n"


def split_stereo_cut(text):
    match = re.search(r"scoreCutData\[2560\]\s*=\s*\{\n((?:0x[0-9a-f]+,|\n)+)\};", text)
    if not match:
        raise ValueError("cannot locate a hexadecimal stereo cut table")
    words = [int(s, 16) for s in re.findall(r"0x[0-9a-f]+", match[1])]
    # The native decoder emits exactly these line breaks and spellings.
    body = "".join(f"{hex(w)}," + ("\n" if i % 16 == 15 else "") for i, w in enumerate(words))
    if len(words) != 2560 or max(words) > 65535 or body != match[1]:
        raise ValueError("unexpected stereo cut table layout")
    left = [w & 255 for w in words]
    changes = bytes((a-b) & 255 for a, b in zip(left, [0]+left[:-1]))
    stereo = bytes(((w >> 8)-l) & 255 for w, l in zip(words, left))
    return text[:match.start(1)], changes + stereo, text[match.end(1):]


def c_string(symbol, text):
    return f"static const char {symbol}[] =\n" + "\n".join(
        json.dumps(line) for line in text.splitlines(keepends=True)) + ";\n"


def embed_shader(work, stem, symbol, source, layout):
    packed = shader_text(source, layout != "plain")
    (work / f"{stem}.packed.metal").write_text(packed)
    if layout == "delta" and stem == "scene":
        prefix, planes, suffix = split_stereo_cut(packed)
        data = "\n".join(",".join(map(str, planes[i:i+32])) + "," for i in range(0,len(planes),32))
        header = (f"#define RUNOUT_SOURCE_BYTES {len(packed.encode())}\n" +
                  c_string("cut_prefix", prefix) + c_string("cut_suffix", suffix) +
                  "static const unsigned char cut_planes[] = {\n" + data + "\n};\n" +
                  (ROOT / "tools/restore_scene.h").read_text())
    else:
        header = c_string(symbol, packed)
    (work / f"{stem}.inc").write_text(header)


def flags(optimization, lto=True):
    return ["xcrun", "--sdk", "macosx", "clang", "-arch", "arm64",
            "-mmacosx-version-min=15.0", *SCORE_FLAGS.get(optimization, [f"-{optimization}"]),
            *(["-flto"] if lto else []), "-Wall", "-Wextra", "-fno-math-errno"]


def prepare_score(work, optimization, lto):
    work.mkdir(parents=True, exist_ok=True)
    src = ROOT / "src"
    subprocess.run([*flags(optimization, lto), "-std=c11", "-c",
                    src / "score.c", "-o", work / "score.o"], check=True)
    engrave = work / "engrave"
    subprocess.run([*flags("Oz"), "-I", src, ROOT / "tools" / "engrave.c",
                    work / "score.o", "-o", engrave], check=True)
    (work / "scorecut.part").write_bytes(subprocess.check_output([engrave]))


def compile_release(work, profile="control", score_work=None):
    src = ROOT / "src"
    host_opt, score_opt, layout, score_lto = PROFILES[profile]
    if score_work is None:
        score_work = work
        prepare_score(work, score_opt, score_lto)
    bundle = work / "RUNOUT.app"
    contents = bundle / "Contents"
    macos = contents / "MacOS"
    resources = contents / "Resources"
    macos.mkdir(parents=True, exist_ok=True)
    resources.mkdir(exist_ok=True)
    (resources / "Disc.icns").write_bytes(make_icon(profile in FILTERED_ICON_PROFILES))
    (contents / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleDevelopmentRegion": "en",
        "CFBundleExecutable": "RUNOUT",
        "CFBundleIdentifier": "local.runout.intro",
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": "RUNOUT",
        "CFBundleIconFile": "Disc.icns",
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": VERSION,
        "CFBundleVersion": "6",
        "LSApplicationCategoryType": "public.app-category.entertainment",
        "LSMinimumSystemVersion": "15.0",
        "NSHighResolutionCapable": True,
    }))
    binary = macos / "RUNOUT"
    cut = (score_work / "scorecut.part").read_text()
    scene = (src / "scene.metal").read_text().replace('#include "scorecut.part"', cut)
    embed_shader(work, "scene", "shader_source", scene, layout)
    embed_shader(work, "optics", "optics_source", (src / "optics.metal").read_text(), layout)
    frameworks = ["AppKit", "AudioToolbox", "CoreAudio", "Metal", "QuartzCore", "CoreVideo"]
    subprocess.run([*flags(host_opt), "-fobjc-arc", "-I", work, src / "main.m", src / "optics.m", score_work / "score.o",
                    "-Wl,-dead_strip", "-o", binary,
                    *(flag for name in frameworks for flag in ("-framework", name))], check=True)
    subprocess.run(["strip", "-x", binary], check=True)
    subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", bundle], check=True)
    subprocess.run(["codesign", "--verify", "--strict", bundle], check=True)
    version = subprocess.check_output([binary, "--version"], text=True).strip()
    if version != f"RUNOUT {VERSION}":
        raise SystemExit(f"Signed executable failed its launch check: {version!r}")
    return bundle


class ExecutableDeflater:
    """Keep one DEFLATE dictionary while refreshing block codes at data changes."""

    # Padding, the start/end of shader strings and the signature superblob.
    boundaries = re.compile(rb"\x00{64,}|}\n+\x00|(?=#include|\xfa\xde\x0c\xc0)")

    def __init__(self):
        self.stream = zlib.compressobj(9, zlib.DEFLATED, -15, 6)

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


def package_release(bundle, package):
    members = ("Info.plist", "MacOS/RUNOUT", "Resources/Disc.icns", "_CodeSignature/CodeResources")
    with zipfile.ZipFile(package, "w") as archive:
        for name in members:
            file = bundle / "Contents" / name
            entry = zipfile.ZipInfo(file.relative_to(bundle.parent).as_posix(), (2026, 1, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = (0o100755 if name == "MacOS/RUNOUT" else 0o100644) << 16
            data = file.read_bytes()
            if name == "MacOS/RUNOUT":
                entry.compress_type = zipfile.ZIP_DEFLATED
                with archive.open(entry, "w") as member:
                    # zipfile computes the CRC and sizes from a single write.
                    # Its public level setting cannot express block boundaries.
                    if hasattr(member, "_compressor"):
                        member._compressor = ExecutableDeflater()
                    member.write(data)
            else:
                archive.writestr(entry, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate", choices=PROFILES, help=f"defaults to the release profile {RELEASE_PROFILE}")
    parser.add_argument("--output-dir", type=Path, help="isolated output with its own work directory")
    parser.add_argument("--expect-sha256", help="require this archive digest before replacing the previous ZIP")
    args = parser.parse_args()
    if args.candidate is not None and not args.output_dir:
        parser.error("--candidate requires --output-dir to protect the current release")
    profile = args.candidate or RELEASE_PROFILE
    dist = args.output_dir.resolve() if args.output_dir else ROOT / "dist"
    work = dist / "work" if args.output_dir else ROOT / "build"
    dist.mkdir(parents=True, exist_ok=True)
    work.mkdir(parents=True, exist_ok=True)
    with (work / "build.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        bundle = compile_release(work, profile)
        package = work / "candidate.zip"
        package_release(bundle, package)
        size = package.stat().st_size
        if size > LIMIT:
            raise SystemExit(f"ZIP exceeds {LIMIT:,} bytes by {size - LIMIT:,} bytes.")
        if args.expect_sha256 and hashlib.sha256(package.read_bytes()).hexdigest() != args.expect_sha256:
            raise SystemExit("Built archive differs from the requested SHA-256; previous ZIP retained.")
        output = dist / "RUNOUT.zip"
        os.replace(package, output)
        print(f"{output}  {size:,} / {LIMIT:,} bytes ({LIMIT - size:,} bytes free)")


if __name__ == "__main__":
    main()
