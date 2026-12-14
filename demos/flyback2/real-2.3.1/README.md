# FLYBACK II REAL 2.3.1

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)　·　[M5の測定記録](../../../docs/measurements.md#optimized)　·　[技術解説](../../../docs/implementation.ja.md#optimized)　·　[How it works](../../../docs/implementation.en.md#optimized)

![FLYBACK II REAL](../../../gallery/flyback2-real-2.3.1.png)

2.3.0と同じ航路で、街と朝日の描画を軽くしました。新曲は150 BPMの「DIE PRESS」です。 最大96コマを先に描くため、その分の画像だけで約759 MiBを使います。2.3.0とは窓や光の見え方も変わります。

The flight follows the 2.3.0 route with revised city and sunlight rendering and a new 150 BPM score, DIE PRESS.

80 s　·　Metal　·　DIE PRESS　·　[1080p · 93,478 B](../../../releases/flyback2/real-2.3.1/FLYBACK2-REAL-2.3.1-1080p.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**1080p**　`cb561395e82e63a0fe65336d245de91c963a4488dafce3b9569f26fcc500d443`

## 配布版との照合 / Reproduce the release

配布版のビルド環境 / Release toolchain　·　Apple Clang 21.0.0 (clang-2100.4.1.1)　·　macOS SDK 27.2　·　zlib 1.2.12

公開ソースから2回ビルドし、両方のZIPを上記のハッシュと照合します。`dist/` は更新しません。

This builds twice and checks both ZIPs against the published hash without updating `dist/`. Use the same toolchain to reproduce the exact bytes.

```sh
python3 -B build.py --check-only --expect-sha256 cb561395e82e63a0fe65336d245de91c963a4488dafce3b9569f26fcc500d443
```
