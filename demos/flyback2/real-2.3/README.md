# FLYBACK II REAL 2.3.0

[作品一覧](../../../README.ja.md)　·　[English](../../../README.md)　·　[制作ノート](../../../docs/techniques.md)　·　[技術解説](../../../docs/implementation.ja.md#ridge)　·　[How it works](../../../docs/implementation.en.md#ridge)

![FLYBACK II REAL](../../../gallery/flyback2-real-2.3.png)

朝霧の港を飛ぶ。四つ打ちの「PRESSURE LINE」が急降下の一拍前に途切れる。 2.2と同じ映像に、150 BPMの新曲を重ねた。41.6秒でキックが消え、54.4秒の急降下でベースと高音の主題が戻る。静止画は同一映像の2.2から採用。

The same sunrise flight as 2.2, scored to the pulsing synths of PRESSURE LINE.

80 s　·　Metal　·　PRESSURE LINE　·　[720p · 168,075 B](../../../releases/flyback2/real-2.3/FLYBACK2-REAL-2.3.0-720p.zip) · [1080p · 168,007 B](../../../releases/flyback2/real-2.3/FLYBACK2-REAL-2.3.0-1080p.zip)

全画面で音が出ます。高速の動きや明滅を含む場合があります。Escで中断できます。未公証のため、ダウンロード後に別のMacで開けるかは未確認です。

## ビルド

Apple Silicon Mac、Python 3、macOS SDKを含むCommand Line Toolsを使います。先に通常版を生成し、次に720p版を生成します。 このREADMEがあるディレクトリで実行します。

```sh
python3 build.py
python3 -B tools/smooth.py
```

ビルド出力はこの作品の `dist/` に入ります。ツールの版や設定で容量とハッシュが変わることがあります。配布済みのZIPは別の `releases/` に保存しています。

## 配布原本の SHA-256

**720p**　`12a91d4001b50f01b8f339c2b1150b395b1074b34dc8d365ff7ace6143b9cd54`

**1080p**　`a27292f9088fb3b69dccae33e7ba2cdfbd80ccce4a8e28ae5a45e443c0b173f4`
