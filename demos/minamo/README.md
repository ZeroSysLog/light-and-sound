# MINAMO 1.0

[作品一覧](../../README.ja.md)　·　[English](../../README.md)　·　[制作ノート](../../docs/techniques.md)　·　[技術解説](../../docs/implementation.ja.md#basin)　·　[How it works](../../docs/implementation.en.md#basin)

![MINAMO](../../gallery/minamo.png)

水盤の縁を打つたびに、反射した光と金属の響きがほどける。 水深48.831 mmを仮定し、横方向の二次振動の周期を曲の一拍に合わせた。165時刻の打撃が水面と響きを同時に動かす。水盤の実測値による校正は行っていない。

Each strike on a basin sends light across the water and a metallic chord into the room.

64 s　·　Metal　·　MINAMO　·　[ZIP · 8,167 B](../../releases/minamo/MINAMO-1.0.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。配布版の圧縮にはPython 3.10以降とZopfli 0.4.3を使います。先頭のコマンドはこの圧縮器をビルド用のフォルダに導入します。 このREADMEがあるディレクトリで実行します。

```sh
python3 -m pip install --target build/pack-zopfli --no-deps --only-binary=:all: zopfli==0.4.3
python3 build.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**Metal**　`4c31148c7972e46d78463ddc343266f9651520928d0ecd825f53f5c587a0adf1`
