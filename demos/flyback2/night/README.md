# FLYBACK II NIGHT 3.1.0

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)　·　[技術解説](../../../docs/implementation.ja.md#stars)　·　[How it works](../../../docs/implementation.en.md#stars)

![FLYBACK II NIGHT](../../../gallery/flyback2-night.png)

機首灯がビルの壁を横切る。月を目印に塔を回り、眼下の車列を追って海へ。 夕景と同じ航路を夜に飛ぶ。60.8秒、画面右下のヘリポートを目印に、交差点の白い前照灯と赤い制動灯を見分けられる。

A landing light sweeps the towers. Follow the traffic back to the moonlit sea.

80 s　·　Metal　·　AXLE　·　[720p · 236,924 B](../../../releases/flyback2/night/FLYBACK2-NIGHT-3.1.0-720p.zip) · [1080p · 236,842 B](../../../releases/flyback2/night/FLYBACK2-NIGHT-3.1.0-1080p.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。先に通常版を生成し、次に720p版を生成します。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
python3 -B tools/smooth.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**720p**　`88b62cf2e4d1c8e06d54c52fcc0eae008987cfc1e067b6d9043d3c9f4f4ed3d7`

**1080p**　`bbe6f919a86ac738fdb17c27b68029a6018ab0f2a1f325d6eaff718805398e06`
