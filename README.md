# Studies in Light and Sound

`light-and-sound` · [日本語](README.ja.md) · [All downloads](releases/README.md) · [Eight techniques](docs/implementation.en.md) · [Production notes (JA)](docs/techniques.md) · [M5 measurements (JA)](docs/measurements.md) · [License](LICENSE)

My love of megademos inspired these short studies. In each one, code generates both the visuals and the music.

<a id="requirements"></a>

## System requirements and playback

**Check your volume before playing.** Some pieces feature rapid spins, steep dives and flashing lights. Extract each ZIP into a separate folder because some editions share the same app name.

| Edition | Requirements | How to play |
|---|---|---|
| RUNOUT, MINAMO, FLYBACK, standard and optimized FLYBACK II editions, and NATIVE INTRO | **Mac with Apple silicon, macOS 15 or later**, Metal, a display and audio output | Open the `.app` in Finder for full-screen playback. No developer tools are required. |
| 4K ROAD and 4K LAUNCH | Mac with Apple silicon, Metal, a display, audio output, **a compiler and the macOS SDK** (Xcode Command Line Tools or equivalent) | Open the `.app`. It compiles the bundled source each time it starts. |
| 4K WEB | macOS, a browser with WebGL 2 and Web Audio, and audio output | Open `FLYBACK2.command` and select **PLAY** in the browser. Press **F** for full screen. |

Press **Esc** to stop playback. The apps are not notarized and the 4K WEB script is unsigned. Launching a downloaded copy on another Mac has not been tested.

**RUNOUT's diffraction effect** requires macOS 26 or later and a Mac that supports Apple GPU Family 10, such as an M5 Mac. Standard rendering works without this effect. Performance measurements were taken on an Apple M5. Playback performance on M1 through M4 Macs remains untested.

If you have the edition with videos, open `media/index.html` in a browser to watch the previews. REAL 2.3.1 has a 16-second excerpt. The NIGHT 3.3.0 entry uses a reference film from 3.1.0. To build from source, follow the links in the film titles below.

## Disclaimer

The apps and source code are provided as is, without warranties. Meeting the requirements above does not guarantee that the software will run correctly or match the playback performance reported in the measurements.

To the extent permitted by law, syszero accepts no liability for damage resulting from use of the software. See section 1 of the [project license](LICENSE) for details.

## Optimized for 1080p at 120 Hz

[How the optimizations work](docs/implementation.en.md#optimized)

Both editions render at 1920×1080 in SDR. They target 120 fps on displays reporting a maximum refresh rate of at least 120 Hz and 60 fps otherwise. On an Apple M5, one of three REAL runs and the single NIGHT run finished without a late frame. [M5 measurements (Japanese)](docs/measurements.md#optimized)

| Still | Film and source | Download |
|---|---|---|
| [<img src="gallery/flyback2-real-2.3.1.png" width="220" alt="FLYBACK II REAL 2.3.1">](gallery/flyback2-real-2.3.1.png) | **[FLYBACK II REAL 2.3.1](demos/flyback2/real-2.3.1/README.md)** · 80 s<br>The flight follows the 2.3.0 route with revised city and sunlight rendering and a new 150 BPM score, DIE PRESS. | [1080p · 93,478 B](releases/flyback2/real-2.3.1/FLYBACK2-REAL-2.3.1-1080p.zip) |
| [<img src="gallery/flyback2-night-3.3.0.png" width="220" alt="FLYBACK II NIGHT 3.3.0">](gallery/flyback2-night-3.3.0.png) | **[FLYBACK II NIGHT 3.3.0](demos/flyback2/night-3.3.0/README.md)** · 80 s<br>The route and score, AXLE, are unchanged. The app computes building and bridge layouts at startup. The reference image is from 3.1.0. | [1080p · 120,000 B](releases/flyback2/night-3.3.0/FLYBACK2-NIGHT-3.3.0-1080p.zip) |


## Flights through light

Choose 720p for lighter rendering or 1080p for detail. REAL 2.2.0 and 2.3.0 pair the same pictures with different scores.

| Still | Film and source | Download |
|---|---|---|
| [<img src="gallery/flyback2-night.png" width="220" alt="FLYBACK II NIGHT 3.1.0">](gallery/flyback2-night.png) | **[FLYBACK II NIGHT 3.1.0](demos/flyback2/night/README.md)** · 80 s<br>A landing light sweeps the towers. Follow the traffic back to the moonlit sea. | [720p · 236,924 B](releases/flyback2/night/FLYBACK2-NIGHT-3.1.0-720p.zip) · [1080p · 236,842 B](releases/flyback2/night/FLYBACK2-NIGHT-3.1.0-1080p.zip) |
| [<img src="gallery/flyback2-dusk.png" width="220" alt="FLYBACK II DUSK 3.0.0">](gallery/flyback2-dusk.png) | **[FLYBACK II DUSK 3.0.0](demos/flyback2/dusk/README.md)** · 80 s<br>Skim the west bank, climb above the rooftops and roll into the evening sun. | [720p · 191,687 B](releases/flyback2/dusk/FLYBACK2-DUSK-3.0.0-720p.zip) · [1080p · 191,613 B](releases/flyback2/dusk/FLYBACK2-DUSK-3.0.0-1080p.zip) |
| [<img src="gallery/flyback2-real-2.3.png" width="220" alt="FLYBACK II REAL 2.3.0">](gallery/flyback2-real-2.3.png) | **[FLYBACK II REAL 2.3.0](demos/flyback2/real-2.3/README.md)** · 80 s<br>The same sunrise flight as 2.2, scored to the pulsing synths of PRESSURE LINE. | [720p · 168,075 B](releases/flyback2/real-2.3/FLYBACK2-REAL-2.3.0-720p.zip) · [1080p · 168,007 B](releases/flyback2/real-2.3/FLYBACK2-REAL-2.3.0-1080p.zip) |
| [<img src="gallery/flyback2-real-2.2.png" width="220" alt="FLYBACK II REAL 2.2.0">](gallery/flyback2-real-2.2.png) | **[FLYBACK II REAL 2.2.0](demos/flyback2/real-2.2/README.md)** · 80 s<br>Wind draws mist across the ridge. FIRST LIGHT leaves the piano hanging in the air. | [720p · 165,728 B](releases/flyback2/real-2.2/FLYBACK2-REAL-2.2.0-720p.zip) · [1080p · 165,659 B](releases/flyback2/real-2.2/FLYBACK2-REAL-2.2.0-1080p.zip) |
| [<img src="gallery/flyback2-real-2.1.png" width="220" alt="FLYBACK II REAL 2.1.0">](gallery/flyback2-real-2.1.png) | **[FLYBACK II REAL 2.1.0](demos/flyback2/real-2.1/README.md)** · 80 s<br>An inverted canal run opens into a sunlit harbour on the first REAL flight. | [1080p · 153,781 B](releases/flyback2/real-2.1/FLYBACK2-REAL-2.1.0-1080p.zip) |


## Original demos

| Still | Film and source | Download |
|---|---|---|
| [<img src="gallery/runout.jpg" width="220" alt="RUNOUT 1.0.5">](gallery/runout.jpg) | **[RUNOUT 1.0.5](demos/runout/README.md)** · 80 s<br>Dive into a record groove. A city of lights resolves into a spinning disc. | [ZIP · 64,860 B](releases/runout/RUNOUT-1.0.5.zip) |
| [<img src="gallery/minamo.png" width="220" alt="MINAMO 1.0">](gallery/minamo.png) | **[MINAMO 1.0](demos/minamo/README.md)** · 64 s<br>Each strike on a basin sends light across the water and a metallic chord into the room. | [ZIP · 8,167 B](releases/minamo/MINAMO-1.0.zip) |
| [<img src="gallery/flyback.png" width="220" alt="FLYBACK 1.0.0">](gallery/flyback.png) | **[FLYBACK 1.0.0](demos/flyback/README.md)** · 80 s<br>Climb out of a predawn canal. Two beats of silence, then a plunge on the kick. | [ZIP · 29,508 B](releases/flyback/FLYBACK-1.0.0.zip) |
| [<img src="gallery/flyback2-original.png" width="220" alt="FLYBACK II 2.0.0">](gallery/flyback2-original.png) | **[FLYBACK II 2.0.0](demos/flyback2/original/README.md)** · 80 s<br>Bank past a tower, rise towards a ringed planet and spiral through hoops of light. | [ZIP · 30,369 B](releases/flyback2/original/FLYBACK2-ORIGINAL-2.0.0.zip) |


## The 4 KiB challenge

Here, 4K means a limit of 4,096 bytes for the entire ZIP. Each edition has different [playback requirements](#requirements).

| Still | Film and source | Download |
|---|---|---|
| [<img src="gallery/flyback2-4k-road.png" width="220" alt="4K ROAD">](gallery/flyback2-4k-road.png) | **[4K ROAD](demos/flyback2/4k-road/README.md)** · 80 s<br>Race along a reflective city road in 1080p with one byte to spare. | [ZIP · 4,095 B](releases/flyback2/4k-road/FLYBACK2-4K-ROAD.zip) |
| [<img src="gallery/flyback2-4k-launch.png" width="220" alt="4K LAUNCH">](gallery/flyback2-4k-launch.png) | **[4K LAUNCH](demos/flyback2/4k-launch/README.md)** · 80 s<br>A tiny launcher compiles the flight, ringing bridge cues and six luminous hoops. | [ZIP · 4,082 B](releases/flyback2/4k-launch/FLYBACK2-4K-LAUNCH.zip) |
| [<img src="gallery/flyback2-4k-web.png" width="220" alt="4K WEB">](gallery/flyback2-4k-web.png) | **[4K WEB](demos/flyback2/4k-web/README.md)** · 80 s<br>A browser flight with a synthesizer and shaders inside a single Mac script. | [ZIP · 3,966 B](releases/flyback2/4k-web/FLYBACK2-4K-WEB.zip) |


## Native size study

| Still | Film and source | Download |
|---|---|---|
| [<img src="gallery/flyback2-4k-native.png" width="220" alt="NATIVE INTRO 1.0">](gallery/flyback2-4k-native.png) | **[NATIVE INTRO 1.0](demos/flyback2/4k-native/README.md)** · 80 s<br>A signed native size study. The executable exceeds the 4,096-byte target. | [ZIP · 11,174 B](releases/research/FLYBACK2-NATIVE-1.0.zip) |

[ZIP checksums](releases/SHA256SUMS)　·　[Release manifest](releases/manifest.json)

## License

Copyright © 2026 syszero

The [project license](LICENSE) covers the apps and source code. It permits personal viewing, noncommercial research and private experiments, noncommercial screenings of the original works and noncommercial redistribution of unchanged individual release ZIPs.

Documentation and measurement reports are licensed under **CC BY 4.0**. Video, music and still images, including the figures in the documentation, are licensed under **CC BY-NC-ND 4.0**.
