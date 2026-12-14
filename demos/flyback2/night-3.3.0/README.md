# FLYBACK II NIGHT 3.3.0

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)　·　[M5の測定記録](../../../docs/measurements.md#optimized)　·　[技術解説](../../../docs/implementation.ja.md#optimized)　·　[How it works](../../../docs/implementation.en.md#optimized)

![FLYBACK II NIGHT](../../../gallery/flyback2-night-3.3.0.png)

航路と曲「AXLE」を保ち、建物や橋の配置を起動時に計算します。参考画像は3.1.0のものです。 海面や空、走行中の車は引き続きコマごとに描きます。

The route and score, AXLE, are unchanged. The app computes building and bridge layouts at startup. The reference image is from 3.1.0.

80 s　·　Metal　·　AXLE　·　[1080p · 120,000 B](../../../releases/flyback2/night-3.3.0/FLYBACK2-NIGHT-3.3.0-1080p.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**1080p**　`5db8dd2100848f436c7e45e96f11317733f48d5abcb8fa6f92458eacc5d4c4c6`

## 配布版との照合 / Reproduce the release

配布版のビルド環境 / Release toolchain　·　Apple Clang 21.0.0 (clang-2100.4.1.1)　·　macOS SDK 27.2　·　zlib 1.2.12

公開ソースから2回ビルドし、両方のZIPを上記のハッシュと照合します。`dist/` は更新しません。

This builds twice and checks both ZIPs against the published hash without updating `dist/`. Use the same toolchain to reproduce the exact bytes.

```sh
python3 -B build.py --check-only --expect-sha256 5db8dd2100848f436c7e45e96f11317733f48d5abcb8fa6f92458eacc5d4c4c6
```
