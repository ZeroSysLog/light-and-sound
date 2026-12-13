# FLYBACK II DUSK 3.0.0

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)

![FLYBACK II DUSK](../../../gallery/flyback2-dusk.png)

西岸のビル街をかすめて上昇。夕日を背に一回転し、東岸の高架へ降りる。 西岸と東岸で別の通りを通り、三連橋の下を逆方向にくぐる。42秒で左に太陽、右に塔と山並みが並ぶ。

Skim the west bank, climb above the rooftops and roll into the evening sun.

80 s　·　Metal　·　AXLE　·　[720p · 191,687 B](../../../releases/flyback2/dusk/FLYBACK2-DUSK-3.0.0-720p.zip) · [1080p · 191,613 B](../../../releases/flyback2/dusk/FLYBACK2-DUSK-3.0.0-1080p.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。先に通常版を生成し、次に720p版を生成します。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
python3 -B tools/smooth.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**720p**　`ceb0a5463b1818509d0a2f136bbf42047c302604695202b2d893ff9bbe81c396`

**1080p**　`68961ac24655b06d5eacb3f3d91d0d86d104535c24f48f508239be779ad44556`
