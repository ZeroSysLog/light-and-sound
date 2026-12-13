# NATIVE INTRO 1.0

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)

![NATIVE INTRO](../../../gallery/flyback2-4k-native.png)

起動スクリプトを使わず、署名したネイティブアプリを小さくする実験。 署名済みMach-O単体の目標は4,096バイト、実測は34,608バイト。ZIPの容量とは区別する。別の研究版はシェーダーの展開方式も変更している。

A signed native size study. The executable exceeds the 4,096-byte target.

80 s　·　Metal　·　[ZIP · 11,174 B](../../../releases/research/FLYBACK2-NATIVE-1.0.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**Metal**　`559c6db2a928e7464bd73bc3cf68efe16254de9879a6b132b653bd274fe59e48`
