# 4K LAUNCH

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)

![4K LAUNCH](../../../gallery/flyback2-4k-launch.png)

橋を告げる鐘、塔の外周、六つの光輪を小さな起動ファイルに収めた。 起動時に圧縮したソースを展開し、コンパイルして再生する。FLYBACK初作と展開後の名前が重なるため、別のフォルダで展開する。

A tiny launcher compiles the flight, ringing bridge cues and six luminous hoops.

80 s　·　Metal + Clang　·　[ZIP · 4,082 B](../../../releases/flyback2/4k-launch/FLYBACK2-4K-LAUNCH.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。再生時にもコンパイラとSDKを使います。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**Metal + Clang**　`e404de3b13824be3bbb378678bdb7988c4f990dd2d631959e3fa89df4863095a`
