# RUNOUT 1.0.5

[作品一覧](../../README.ja.md)　·　[English](../../README.md)　·　[制作ノート](../../docs/techniques.md)　·　[技術解説](../../docs/implementation.ja.md#diffraction)　·　[How it works](../../docs/implementation.en.md#diffraction)

![RUNOUT](../../gallery/runout.jpg)

レコードの溝へ潜り、音が灯る街から一枚の盤面へ引いていく。 ステレオの振幅を盤面に刻み、旋律の発音時刻を窓明かりに使う。M5向けの回折光は16本の溝から返る3波長の光を合成する。

Dive into a record groove. A city of lights resolves into a spinning disc.

80 s　·　Metal　·　[ZIP · 64,860 B](../../releases/runout/RUNOUT-1.0.5.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。ビルドはmacOS 26 SDK以降を想定し、M5の回折表現にはmacOS 26以降を使います。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**Metal**　`bb5297fbb3a4e7654dd788aede6be8c012b7be237c5430a05d6d0184fe48278f`
