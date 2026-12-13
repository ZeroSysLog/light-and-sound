# 4K WEB

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)

![4K WEB](../../../gallery/flyback2-4k-web.png)

シェーダーとシンセを一本に詰め、ブラウザで飛ぶ。 macOSのスクリプトが一時フォルダにHTMLを展開する。WebGL 2とWeb Audioに対応したブラウザでPLAYを選ぶ。Fで全画面、Escで停止。

A browser flight with a synthesizer and shaders inside a single Mac script.

80 s　·　WebGL 2　·　[ZIP · 3,966 B](../../../releases/flyback2/4k-web/FLYBACK2-4K-WEB.zip)

ブラウザで音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

macOS、Python 3、Node.jsとnpmを使います。最初のコマンドでビルド用の依存パッケージを取得します。 このREADMEがあるディレクトリで実行します。

```sh
npm ci --ignore-scripts
python3 build.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**WebGL 2**　`e21ed2362593d863ad39edf4bd19b9a8e315de80333c12cd41e77cef91d5e746`
