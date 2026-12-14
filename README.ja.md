# 光と音の習作集

`light-and-sound`　·　[English](README.md)　·　[全ZIPと旧版](releases/README.md)　·　[8つの技術解説](docs/implementation.ja.md)　·　[制作ノート](docs/techniques.md)　·　[M5の測定記録](docs/measurements.md)　·　[ライセンス](LICENSE.ja.md)

メガデモに憧れて作った、映像も音楽もコードで生み出す習作集です。

<a id="requirements"></a>

## 動作環境と再生方法

**再生前に音量をご確認ください。** 高速の回転、急降下、光の明滅を含む作品があります。同名のアプリがあるため、ZIPは版ごとに別のフォルダに展開してください。

| 版 | 必要な環境 | 再生方法 |
|---|---|---|
| RUNOUT、MINAMO、FLYBACK、FLYBACK IIの通常版・最適化版、NATIVE INTRO | **Apple Silicon搭載Mac、macOS 15以降**、Metal、ディスプレイ、音声出力 | Finderで `.app` を開くと全画面で始まります。開発ツールは不要です。 |
| 4K ROAD・4K LAUNCH | Apple Silicon搭載Mac、Metal、ディスプレイ、音声出力、**Xcode Command Line Tools相当のコンパイラとmacOS SDK** | `.app` を開くたびに、内蔵ソースをコンパイルしてから再生します。 |
| 4K WEB | macOS、WebGL 2とWeb Audioに対応したブラウザ、音声出力 | `FLYBACK2.command` を開き、ブラウザで **PLAY** を選びます。**F** で全画面に切り替えられます。 |

**Esc** で再生を停止できます。配布アプリは未公証で、4K WEBのスクリプトは未署名です。別のMacにダウンロードした後の起動は未確認です。

**RUNOUTの追加表現**　盤面の回折光を描くには、Apple GPU Family 10に対応するMac（M5など）とmacOS 26以降が必要です。この機能が使えない場合は通常の描画で再生します。実機測定にはApple M5を使いました。M1〜M4での再生性能は未測定です。

動画付きのセットでは、`media/index.html` をブラウザで開くと試写できます。REAL 2.3.1は16秒の抜粋、NIGHT 3.3.0には3.1.0の参考映像を収録しています。ソースからビルドする場合は、下の作品名から各作品の手順を参照してください。

## 免責事項

本作品集のアプリとソースコードは、現状のまま無保証で提供します。上記の動作環境を満たしていても、正常な動作や測定記録と同じ再生性能を保証するものではありません。

法令上認められる範囲で、作者の syszero は、本ソフトウェアの使用により生じた損害について責任を負いません。詳しくは[利用条件](LICENSE.ja.md)の第1節をご覧ください。

## 1080p・120 Hz向け最適化版

[最適化の技術解説](docs/implementation.ja.md#optimized)

両版とも1920×1080のSDRで描画します。画面の最大リフレッシュレートが120 Hz以上なら120 fps、それ以外は60 fpsが目標です。Apple M5で全編を遅延なく表示できたのは、REALが3回中1回、NIGHTが1回中1回でした。[実測値と測定条件](docs/measurements.md#optimized)

| 場面 | 作品・ソース | ダウンロード |
|---|---|---|
| [<img src="gallery/flyback2-real-2.3.1.png" width="220" alt="FLYBACK II REAL 2.3.1">](gallery/flyback2-real-2.3.1.png) | **[FLYBACK II REAL 2.3.1](demos/flyback2/real-2.3.1/README.md)** · 80 s<br>2.3.0と同じ航路で、街と朝日の描画を軽くしました。新曲は150 BPMの「DIE PRESS」です。 | [1080p · 93,478 B](releases/flyback2/real-2.3.1/FLYBACK2-REAL-2.3.1-1080p.zip) |
| [<img src="gallery/flyback2-night-3.3.0.png" width="220" alt="FLYBACK II NIGHT 3.3.0">](gallery/flyback2-night-3.3.0.png) | **[FLYBACK II NIGHT 3.3.0](demos/flyback2/night-3.3.0/README.md)** · 80 s<br>航路と曲「AXLE」を保ち、建物や橋の配置を起動時に計算します。参考画像は3.1.0のものです。 | [1080p · 120,000 B](releases/flyback2/night-3.3.0/FLYBACK2-NIGHT-3.3.0-1080p.zip) |


## 光の三景

720pは描画負荷を抑え、1080pは窓枠や山の稜線まで細かく描きます。REAL 2.2.0と2.3.0は同じ映像で曲を聴き比べられます。

| 場面 | 作品・ソース | ダウンロード |
|---|---|---|
| [<img src="gallery/flyback2-night.png" width="220" alt="FLYBACK II NIGHT 3.1.0">](gallery/flyback2-night.png) | **[FLYBACK II NIGHT 3.1.0](demos/flyback2/night/README.md)** · 80 s<br>機首灯がビルの壁を横切る。月を目印に塔を回り、眼下の車列を追って海へ。 | [720p · 236,924 B](releases/flyback2/night/FLYBACK2-NIGHT-3.1.0-720p.zip) · [1080p · 236,842 B](releases/flyback2/night/FLYBACK2-NIGHT-3.1.0-1080p.zip) |
| [<img src="gallery/flyback2-dusk.png" width="220" alt="FLYBACK II DUSK 3.0.0">](gallery/flyback2-dusk.png) | **[FLYBACK II DUSK 3.0.0](demos/flyback2/dusk/README.md)** · 80 s<br>西岸のビル街をかすめて上昇。夕日を背に一回転し、東岸の高架へ降りる。 | [720p · 191,687 B](releases/flyback2/dusk/FLYBACK2-DUSK-3.0.0-720p.zip) · [1080p · 191,613 B](releases/flyback2/dusk/FLYBACK2-DUSK-3.0.0-1080p.zip) |
| [<img src="gallery/flyback2-real-2.3.png" width="220" alt="FLYBACK II REAL 2.3.0">](gallery/flyback2-real-2.3.png) | **[FLYBACK II REAL 2.3.0](demos/flyback2/real-2.3/README.md)** · 80 s<br>朝霧の港を飛ぶ。四つ打ちの「PRESSURE LINE」が急降下の一拍前に途切れる。 | [720p · 168,075 B](releases/flyback2/real-2.3/FLYBACK2-REAL-2.3.0-720p.zip) · [1080p · 168,007 B](releases/flyback2/real-2.3/FLYBACK2-REAL-2.3.0-1080p.zip) |
| [<img src="gallery/flyback2-real-2.2.png" width="220" alt="FLYBACK II REAL 2.2.0">](gallery/flyback2-real-2.2.png) | **[FLYBACK II REAL 2.2.0](demos/flyback2/real-2.2/README.md)** · 80 s<br>山の稜線と風に流れる朝霧。弦の刻みが止まり、ピアノの余韻だけが残る。 | [720p · 165,728 B](releases/flyback2/real-2.2/FLYBACK2-REAL-2.2.0-720p.zip) · [1080p · 165,659 B](releases/flyback2/real-2.2/FLYBACK2-REAL-2.2.0-1080p.zip) |
| [<img src="gallery/flyback2-real-2.1.png" width="220" alt="FLYBACK II REAL 2.1.0">](gallery/flyback2-real-2.1.png) | **[FLYBACK II REAL 2.1.0](demos/flyback2/real-2.1/README.md)** · 80 s<br>朝の運河を背面飛行で抜け、二回転しながら光の差す港に戻る。 | [1080p · 153,781 B](releases/flyback2/real-2.1/FLYBACK2-REAL-2.1.0-1080p.zip) |


## 原点の4作品

| 場面 | 作品・ソース | ダウンロード |
|---|---|---|
| [<img src="gallery/runout.jpg" width="220" alt="RUNOUT 1.0.5">](gallery/runout.jpg) | **[RUNOUT 1.0.5](demos/runout/README.md)** · 80 s<br>レコードの溝へ潜り、音が灯る街から一枚の盤面へ引いていく。 | [ZIP · 64,860 B](releases/runout/RUNOUT-1.0.5.zip) |
| [<img src="gallery/minamo.png" width="220" alt="MINAMO 1.0">](gallery/minamo.png) | **[MINAMO 1.0](demos/minamo/README.md)** · 64 s<br>水盤の縁を打つたびに、反射した光と金属の響きがほどける。 | [ZIP · 8,167 B](releases/minamo/MINAMO-1.0.zip) |
| [<img src="gallery/flyback.png" width="220" alt="FLYBACK 1.0.0">](gallery/flyback.png) | **[FLYBACK 1.0.0](demos/flyback/README.md)** · 80 s<br>夜明け前の水路から街の上へ。二拍の静寂のあと、次のキックで急降下。 | [ZIP · 29,508 B](releases/flyback/FLYBACK-1.0.0.zip) |
| [<img src="gallery/flyback2-original.png" width="220" alt="FLYBACK II 2.0.0">](gallery/flyback2-original.png) | **[FLYBACK II 2.0.0](demos/flyback2/original/README.md)** · 80 s<br>塔を巻いて街の上へ。環のある惑星を見上げ、二回転で光輪に飛び込む。 | [ZIP · 30,369 B](releases/flyback2/original/FLYBACK2-ORIGINAL-2.0.0.zip) |


## 4 KiB への挑戦

ここでの4Kは配布ZIPの容量上限、4,096バイトを指します。版ごとに[動作環境](#requirements)が異なります。

| 場面 | 作品・ソース | ダウンロード |
|---|---|---|
| [<img src="gallery/flyback2-4k-road.png" width="220" alt="4K ROAD">](gallery/flyback2-4k-road.png) | **[4K ROAD](demos/flyback2/4k-road/README.md)** · 80 s<br>光沢のある市街路を駆け抜ける。ZIPの残りは1バイト。 | [ZIP · 4,095 B](releases/flyback2/4k-road/FLYBACK2-4K-ROAD.zip) |
| [<img src="gallery/flyback2-4k-launch.png" width="220" alt="4K LAUNCH">](gallery/flyback2-4k-launch.png) | **[4K LAUNCH](demos/flyback2/4k-launch/README.md)** · 80 s<br>橋を告げる鐘、塔の外周、六つの光輪を小さな起動ファイルに収めた。 | [ZIP · 4,082 B](releases/flyback2/4k-launch/FLYBACK2-4K-LAUNCH.zip) |
| [<img src="gallery/flyback2-4k-web.png" width="220" alt="4K WEB">](gallery/flyback2-4k-web.png) | **[4K WEB](demos/flyback2/4k-web/README.md)** · 80 s<br>シェーダーとシンセを一本に詰め、ブラウザで飛ぶ。 | [ZIP · 3,966 B](releases/flyback2/4k-web/FLYBACK2-4K-WEB.zip) |


## ネイティブ版の研究

| 場面 | 作品・ソース | ダウンロード |
|---|---|---|
| [<img src="gallery/flyback2-4k-native.png" width="220" alt="NATIVE INTRO 1.0">](gallery/flyback2-4k-native.png) | **[NATIVE INTRO 1.0](demos/flyback2/4k-native/README.md)** · 80 s<br>起動スクリプトを使わず、署名したネイティブアプリを小さくする実験。 | [ZIP · 11,174 B](releases/research/FLYBACK2-NATIVE-1.0.zip) |

[ZIPのSHA-256](releases/SHA256SUMS)　·　[版と展開名の対応](releases/manifest.json)

## ライセンス

Copyright © 2026 syszero

アプリとソースコードには[独自の利用条件](LICENSE.ja.md)が適用されます。個人での鑑賞、非営利の研究や手元での改造、原版の非営利上映、作品別ZIPを変更せずに行う非営利の再配布が可能です。

解説・測定記録の文章は **CC BY 4.0**、映像・音楽・静止画は **CC BY-NC-ND 4.0** です。解説中の図版にも映像・静止画の条件が適用されます。
