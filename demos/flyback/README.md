# FLYBACK 1.0.0

[作品一覧](../../README.ja.md)　·　[English](../../README.md)　·　[制作ノート](../../docs/techniques.md)

![FLYBACK](../../gallery/flyback.png)

夜明け前の水路から街の上へ。二拍の静寂のあと、次のキックで急降下。 往路でくぐる橋を上空から再び見せる。飛行経路と音源をコードで生成し、専用アイコンと署名も合わせて32 KiBに収めた。

Climb out of a predawn canal. Two beats of silence, then a plunge on the kick.

80 s　·　Metal　·　FLYBACK　·　[ZIP · 29,508 B](../../releases/flyback/FLYBACK-1.0.0.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**Metal**　`c0ee1d19258d14592ef4d3685f33d1b1c3081d29ba972cf4a12a89b13d8c19cf`
