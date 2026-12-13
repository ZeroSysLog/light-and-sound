# FLYBACK II REAL 2.2.0

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)　·　[技術解説](../../../docs/implementation.ja.md#ridge)　·　[How it works](../../../docs/implementation.en.md#ridge)

![FLYBACK II REAL](../../../gallery/flyback2-real-2.2.png)

山の稜線と風に流れる朝霧。弦の刻みが止まり、ピアノの余韻だけが残る。 2.1の航路を保ち、建物の外装や室内、山肌、波を作り直した。6.4秒と73.6秒の橋で三つの金属音が逆向きに動く。

Wind draws mist across the ridge. FIRST LIGHT leaves the piano hanging in the air.

80 s　·　Metal　·　FIRST LIGHT　·　[720p · 165,728 B](../../../releases/flyback2/real-2.2/FLYBACK2-REAL-2.2.0-720p.zip) · [1080p · 165,659 B](../../../releases/flyback2/real-2.2/FLYBACK2-REAL-2.2.0-1080p.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。先に通常版を生成し、次に720p版を生成します。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
python3 -B tools/smooth.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**720p**　`8a801bf6df4c9e011c678ddf0438857a7b529d3174dff532f287ef18e821a29c`

**1080p**　`4b6a24dfce1d127fd1818ec03f0e4d9ef3961339a077409d4bcb86d30a95c03e`
