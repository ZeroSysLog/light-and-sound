# 4K ROAD

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)　·　[技術解説](../../../docs/implementation.ja.md#road)　·　[How it works](../../../docs/implementation.en.md#road)

![4K ROAD](../../../gallery/flyback2-4k-road.png)

光沢のある市街路を駆け抜ける。ZIPの残りは1バイト。 起動時にコンパイルする。ZIPの容量制限は4,096バイト。映像の解像度は1920×1080。

Race along a reflective city road in 1080p with one byte to spare.

80 s　·　Metal + Clang　·　[ZIP · 4,095 B](../../../releases/flyback2/4k-road/FLYBACK2-4K-ROAD.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。再生時にもコンパイラとSDKを使います。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**Metal + Clang**　`da53ec45cb8347f93862c4ef4f0e3ab4fbadc40838f134b401dfc93e4cd1f5ef`
