# 光と音の習作集　配布ZIP一覧

[作品一覧](../README.ja.md)　·　[English](../README.md)　·　[動作環境](../README.ja.md#requirements)　·　[System requirements](../README.md#requirements)　·　[照合一覧](SHA256SUMS)　·　[記録と原本の対応](manifest.json)

**版ごとに別フォルダで展開してください。** 同じ名前のアプリになる版があります。720pは軽量版、1080pは高精細版です。アプリは未公証です。音と明滅、急な回転があります。再生を止めるにはEscを押してください。

Extract each edition separately. Some apps share a name after extraction. These builds are not notarized. Expect sound, flashes and rapid movement. Press Esc to stop.

[上映・再配布の条件](../LICENSE.ja.md)　·　[Screening and redistribution terms](../LICENSE)

このフォルダで `shasum -a 256 -c SHA256SUMS` を実行するとZIPを照合できます。`manifest.json` の原本と記録のパスは制作時の識別情報です。ファイル名を整理し、ZIPの内容と圧縮状態は維持しました。

## 作品 / Films

ROADとLAUNCHは起動時にCommand Line ToolsとmacOS SDKが必要です。WEBは未署名のスクリプトでブラウザを開きます。

| ZIP | 方式・解像度 | バイト | 展開後 |
|---|---|---:|---|
| [FLYBACK II REAL 2.3.1](flyback2/real-2.3.1/FLYBACK2-REAL-2.3.1-1080p.zip) | 1080p | 93,478 | `FLYBACK2-REAL.app` |
| [FLYBACK II NIGHT 3.3.0](flyback2/night-3.3.0/FLYBACK2-NIGHT-3.3.0-1080p.zip) | 1080p | 120,000 | `FLYBACK2-NIGHT-120.app` |
| [FLYBACK II NIGHT 3.1.0](flyback2/night/FLYBACK2-NIGHT-3.1.0-720p.zip) | 720p | 236,924 | `FLYBACK2-NIGHT-720p.app` |
| [FLYBACK II NIGHT 3.1.0](flyback2/night/FLYBACK2-NIGHT-3.1.0-1080p.zip) | 1080p | 236,842 | `FLYBACK2-NIGHT.app` |
| [FLYBACK II DUSK 3.0.0](flyback2/dusk/FLYBACK2-DUSK-3.0.0-720p.zip) | 720p | 191,687 | `FLYBACK2-DUSK-720p.app` |
| [FLYBACK II DUSK 3.0.0](flyback2/dusk/FLYBACK2-DUSK-3.0.0-1080p.zip) | 1080p | 191,613 | `FLYBACK2-DUSK.app` |
| [FLYBACK II REAL 2.3.0](flyback2/real-2.3/FLYBACK2-REAL-2.3.0-720p.zip) | 720p | 168,075 | `FLYBACK2-REAL-720p.app` |
| [FLYBACK II REAL 2.3.0](flyback2/real-2.3/FLYBACK2-REAL-2.3.0-1080p.zip) | 1080p | 168,007 | `FLYBACK2-REAL.app` |
| [FLYBACK II REAL 2.2.0](flyback2/real-2.2/FLYBACK2-REAL-2.2.0-720p.zip) | 720p | 165,728 | `FLYBACK2-REAL-720p.app` |
| [FLYBACK II REAL 2.2.0](flyback2/real-2.2/FLYBACK2-REAL-2.2.0-1080p.zip) | 1080p | 165,659 | `FLYBACK2-REAL.app` |
| [FLYBACK II REAL 2.1.0](flyback2/real-2.1/FLYBACK2-REAL-2.1.0-1080p.zip) | 1080p | 153,781 | `FLYBACK2-REAL.app` |
| [RUNOUT 1.0.5](runout/RUNOUT-1.0.5.zip) | Metal | 64,860 | `RUNOUT.app` |
| [MINAMO 1.0](minamo/MINAMO-1.0.zip) | Metal | 8,167 | `MINAMO.app` |
| [FLYBACK 1.0.0](flyback/FLYBACK-1.0.0.zip) | Metal | 29,508 | `FLYBACK.app` |
| [FLYBACK II 2.0.0](flyback2/original/FLYBACK2-ORIGINAL-2.0.0.zip) | Metal | 30,369 | `FLYBACK2.app` |
| [4K ROAD](flyback2/4k-road/FLYBACK2-4K-ROAD.zip) | Metal + Clang | 4,095 | `FlyBack2.app` |
| [4K LAUNCH](flyback2/4k-launch/FLYBACK2-4K-LAUNCH.zip) | Metal + Clang | 4,082 | `FLYBACK.app` |
| [4K WEB](flyback2/4k-web/FLYBACK2-4K-WEB.zip) | WebGL 2 | 3,966 | `FLYBACK2.command` |

## 旧版 / Archive

RUNOUTの通常再生には1.0.5を推奨します。1.0.1〜1.0.3は上映時に保存した入力ZIP、1.0.4は版別の配布ZIPです。[実表示の比較](../docs/measurements.md)

| ZIP | 方式・解像度 | バイト | 展開後 |
|---|---|---:|---|
| [RUNOUT 1.0.4](archive/runout/RUNOUT-1.0.4.zip) | Metal | 65,036 | `RUNOUT.app` |
| [RUNOUT 1.0.3](archive/runout/RUNOUT-1.0.3.zip) | Metal | 64,903 | `RUNOUT.app` |
| [RUNOUT 1.0.2](archive/runout/RUNOUT-1.0.2.zip) | Metal | 64,751 | `RUNOUT.app` |
| [RUNOUT 1.0.1](archive/runout/RUNOUT-1.0.1.zip) | Metal | 63,682 | `RUNOUT.app` |

## 研究版 / Research

署名済み実行ファイルを4,096バイトにする目標は両版とも未達です。Rはシェーダーを起動時に展開する実験で、ZIPだけを収録しました。

| ZIP | 方式・解像度 | バイト | 展開後 |
|---|---|---:|---|
| [NATIVE INTRO 1.0](research/FLYBACK2-NATIVE-1.0.zip) | Metal | 11,174 | `FLYBACK2N.app` |
| [NATIVE INTRO R 1.0](research/FLYBACK2-NATIVE-R-1.0.zip) | Metal | 11,386 | `FLYBACK2R.app` |
