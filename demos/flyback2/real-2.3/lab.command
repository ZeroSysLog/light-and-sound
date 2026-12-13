#!/usr/bin/env python3
"""Measure a signed FLYBACK II REAL release on the GPU without opening a window or playing audio."""

import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

sys.dont_write_bytecode = True
import build

ROOT = Path(__file__).resolve().parent
TIMES = [1.6, 4.4, 6.25, 6.4, 6.55, 8.4, 12.8, 13.28, 13.76, 18.6, 19, 19.6,
         21.4, 22, 25.6, 30.4, 32.8, 35.2, 38, 40, 42, 43.6, 45, 47, 50.8, 53.6,
         54.4, 55.6, 56.3, 57.6, 58.9, 60.4, 62, 63.6, 67.2, 69.2, 71, 73.4, 73.6, 73.8, 78, 78.2]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def measure(work, times, report):
    def pin(name):
        data = (ROOT / name).read_bytes()
        (work / Path(name).name).write_bytes(data)
        report["inputs_sha256"][name] = sha(data)
        return data

    package = pin("dist/" + build.ZIP)
    manifest = json.loads(pin("reports/release.json"))
    if sha(package) != manifest["selected"]["zip_sha256"]:
        raise ValueError("配布ZIPとビルド記録が一致しません。")
    pin("lab.command")
    pin("tools/lab.m")
    for name in ("src/flight.c", "src/flight.h", "src/scene.metal", "src/sunmap.h", "build.py"):
        if sha(pin(name)) != manifest["inputs_sha256"][name]:
            raise ValueError(f"配布時の入力と異なります　{name}")

    msl = (work / "scene.metal").read_bytes()
    with zipfile.ZipFile(work / build.ZIP) as bundle:
        binary = bundle.read(f"{build.APP}/Contents/{build.EXE}")
    pos = binary.find(msl + b"\0")
    if pos < 0 or sha(msl) != manifest["shader"]["sha256"]:
        raise ValueError("配布ZIP中のシェーダーを照合できません。")
    (work / "embedded.metal").write_bytes(binary[pos:pos+len(msl)])
    report.update(binary_sha256=sha(binary), embedded_msl_sha256=sha(msl))

    # Exercise the signed app separately. --probe creates both playback pipelines
    # without activating AppKit, presenting a frame or opening an audio device.
    executable = build.extract(work / build.ZIP, work, manifest)
    probe = subprocess.run([executable, "--probe"], capture_output=True, text=True, timeout=60)
    report["app_probe"] = {"exit_code": probe.returncode,
                           "stdout": probe.stdout.strip(), "stderr": probe.stderr.strip()}
    lines = probe.stdout.strip().splitlines()
    if len(lines) > 1:
        report["app_probe"]["sunmap"] = json.loads(lines[-1])
    print(build.NAME, "--probe", probe.returncode, probe.stdout.strip(), probe.stderr.strip(), flush=True)

    flags = build.compiler_flags(manifest["profile"])["flight"]
    if flags != manifest["flags"]["flight"]:
        raise ValueError("飛行コードのコンパイラ設定が異なります。")
    subprocess.run([*build.CLANG, *flags, "-c", "flight.c", "-o", "flight.o"], cwd=work, check=True)
    report["flight_object_sha256"] = sha((work / "flight.o").read_bytes())
    if report["flight_object_sha256"] != manifest["objects"]["flight"]["sha256"]:
        raise ValueError("飛行コードを同一バイナリに再現できません。")
    subprocess.run([*build.CLANG, "-arch", "arm64", "-mmacosx-version-min=15.0", "-O2",
                    "-fobjc-arc", "lab.m", "flight.o", "-framework", "Metal", "-framework",
                    "Foundation", "-framework", "CoreGraphics", "-framework", "QuartzCore", "-o", "lab"], cwd=work, check=True)
    report["lab_sha256"] = sha((work / "lab").read_bytes())
    for mode in ("sdr", "edr"):
        result = subprocess.run([work / "lab", "embedded.metal", mode, *map(str, times)],
                                cwd=work, stdout=subprocess.PIPE, timeout=180)
        if not result.stdout:
            raise ValueError(f"{mode} GPU計測器の出力がありません。")
        gpu = json.loads(result.stdout)
        if gpu.get("msl_sha256") != sha(msl):
            raise ValueError("GPU計測器の入力が配布ZIPと一致しません。")
        gpu["exit_code"] = result.returncode
        report[mode] = gpu
        if result.returncode:
            report.update(status=gpu["status"], reason=gpu.get("reason", mode))
            return result.returncode
        if (gpu["status"] != "measured" or len(gpu["times"]) != len(times) or
                any(abs(t-row["seconds"]) > 1e-5 for t,row in zip(times,gpu["times"]))):
            raise ValueError(f"{mode} 全時刻の結果が揃っていません。")
        worst = max(gpu["times"], key=lambda r: r["median_ms"])
        print(f"{mode.upper()} {gpu['gpu']}  {len(times)}時刻  最長中央値 "
              f"{worst['median_ms']:.3f} ms / {worst['seconds']:.2f}秒", flush=True)
    if probe.returncode:
        report.update(status="error", reason="計測器で描画できましたが、配布アプリの初期化に失敗しました。")
        return 1
    maps = [report[key]["sunmap"] for key in ("app_probe", "sdr", "edr")]
    if not all(m["success"] and m["texture_sha256"] for m in maps):
        raise ValueError("太陽光の深度マップを検証できません。")
    report["sunmap_hashes_match"] = len({m["texture_sha256"] for m in maps}) == 1
    report["status"] = "measured"
    return 0


def main():
    parser = argparse.ArgumentParser(description="配布ZIPのシェーダーと飛行コードで1080p SDR・EDRのGPU時間と画素を検査します。画面表示と音声は対象外です。")
    parser.add_argument("--times", nargs="+", type=float, default=TIMES, metavar="秒",
                        help="検査する曲中時刻を指定。省略時は両方向の橋、急旋回、上昇、俯瞰、降下を含む全42時刻")
    args = parser.parse_args()
    if not all(0 <= t < 80 for t in args.times):
        parser.error("時刻は0秒以上、80秒未満で指定してください。")
    base = ROOT / "build/lab"
    base.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix=datetime.now().strftime("%Y%m%d-%H%M%S-"), dir=base))
    report = {"scope": "1920x1080 SDR and EDR. Serialized Metal commands, last frame read back and checked separately",
              "presentation_measured": False, "audio_measured": False,
              "requested_seconds": args.times, "inputs_sha256": {}, "run": work.name}
    try:
        code = measure(work, args.times, report)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError, zipfile.BadZipFile) as exc:
        report.update(status="error", reason=f"{exc}  必要なら ./build.py で配布物を作り直してください。")
        code = 1
    report["exit_code"] = code
    output = work / "result.json"
    output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    if args.times == TIMES:
        # Publish only the complete schedule. Short exploratory runs keep their own JSON.
        reports = ROOT / "reports"
        reports.mkdir(exist_ok=True)
        staged = work / "published.json"
        staged.write_bytes(output.read_bytes())
        staged.replace(reports / "lab.json")
    print(report["status"], report.get("reason", ""), output, sep="\n")
    return code


if __name__ == "__main__":
    sys.exit(main())
