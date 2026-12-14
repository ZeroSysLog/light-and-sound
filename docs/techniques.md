# 光と音を組み立てる

[作品一覧](../README.ja.md)　·　[上映とオフスクリーン測定](measurements.md)　·　[配布版の照合](../releases/README.md)

場面ごとの仕組みと比較画像を、[8つの技術解説](implementation.ja.md) と [Eight techniques](implementation.en.md) にまとめました。

## 音を画面に刻む

[RUNOUT](../demos/runout/README.md) の盤面には、ステレオ出力の左右の振幅を刻んでいます。街では譜面から音が立ち上がる瞬間を読み、窓と環を光らせます。盤面に戻ると、溝が光をどの方向へ返すかが見え方を決めます。M5向けの経路では、複数の波長と隣り合う溝の計算に行列積を使いました。

比較のときは、同じカメラで同じ時刻を描きます。最初に画素の差を調べ、次にGPU時間を比べ、最後に音を出して実際の画面でコマの間隔を計ります。とくに盤面へ引く箇所は、画面の広い範囲を溝が占めるため、全編の平均だけでは改善を見落とします。

[MINAMO](../demos/minamo/README.md) では、演奏の打点が水面と器の音の共通入力です。波の高さで水面の位置を、傾きで照明の反射を、曲率で水底に集まる光の強さを求めます。集光は近似で、砕波や飛沫はモデルに含めていません。

## 同じ街を聴き比べる

[FLYBACK](../demos/flyback/README.md) から [FLYBACK II](../demos/flyback2/original/README.md) へ、橋、塔、急降下の位置を音楽の区切りに合わせてきました。[REAL 2.1](../demos/flyback2/real-2.1/README.md) では光輪を外し、固定した街と光源を往路と復路で見せています。

[REAL 2.2](../demos/flyback2/real-2.2/README.md) と [REAL 2.3.0](../demos/flyback2/real-2.3/README.md) の試写には同じ映像を使っています。41.6秒の山並みと54.4秒の急降下に注目すると、「FIRST LIGHT」の弦とピアノ、「PRESSURE LINE」のシンセと低音が、同じ飛行に異なる速さの感覚を与えます。

[DUSK](../demos/flyback2/dusk/README.md) と [NIGHT 3.1.0](../demos/flyback2/night/README.md) では、航路と「AXLE」をそろえました。夕景の逆光で輪郭が強く出る場所を、夜は街灯、機首灯、車列の光で描き分けています。

## 1080pで120 Hzを目指す

[REAL 2.3.1](../demos/flyback2/real-2.3.1/README.md) は建物の配置を先に決め、描画に余裕のある場面で後のコマも描いておきます。曲は「DIE PRESS」に替わり、朝の光や窓の描写にも変更があります。[NIGHT 3.3.0](../demos/flyback2/night-3.3.0/README.md) は「AXLE」を引き継ぎ、街の固定部分を起動時に計算します。

120 Hzでは1コマの持ち時間は約8.33 msです。描画時間が短くても、画面への提示が間に合うとは限りません。[事前計算の仕組み](implementation.ja.md#optimized) と [M5での上映記録](measurements.md#optimized) をあわせてご覧ください。

## 4 KiBの中で何を動かすか

| 版 | 再生の仕組み | 必要なもの |
|---|---|---|
| [WEB](../demos/flyback2/4k-web/README.md) | スクリプトがHTMLを展開し、映像と音源をブラウザで生成 | macOS、WebGL 2、Web Audio |
| [LAUNCH](../demos/flyback2/4k-launch/README.md) | 起動時に圧縮したソースを展開し、コンパイルして実行 | Apple Silicon、コンパイラ、macOS SDK |
| [ROAD](../demos/flyback2/4k-road/README.md) | LAUNCHと同じ方式で光沢のある道路とロゴを描画 | Apple Silicon、コンパイラ、macOS SDK |
| [NATIVE INTRO](../demos/flyback2/4k-native/README.md) | 署名済み実行ファイルを直接起動 | Apple Silicon、Metal、音声出力 |

上の3版は配布ZIPが4 KiB以内です。NATIVE INTROでは、署名を含む実行ファイルそのものを4 KiBにする目標が残りました。アプリを展開して再圧縮するとZIPのサイズが変わるため、比較には配布原本を使います。

## 記録の読み方

RUNOUT、FLYBACK、FLYBACK II初版、4K WEBの動画にはCPU参照描画を使いました。他の版も、試写のフレームレートとアプリを再生したときの表示間隔は別々に評価しています。音源のファイル照合だけではスピーカーでの聴こえ方は分かりません。

各作品のフォルダには独立したビルドに使う入力を収録しました。研究途中の候補、計測用の作業ディレクトリ、試写を再生成する一式は制作環境に残しています。[測定記録](measurements.md) のSHA-256から、[配布一覧](../releases/manifest.json) で対象のZIPと元の記録を照合できます。
