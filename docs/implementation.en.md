# Eight techniques for making light and sound with code

[日本語](implementation.ja.md) · [All films](../README.md) · [Production notes (Japanese)](techniques.md) · [M5 measurements (Japanese)](measurements.md)

How close do you have to get to a record groove before it looks like a city? Can one note break apart a word reflected in water? These eight examples start with a moment in a film, follow it into the code and show how we checked the result. Times are in seconds from the start of each film.

| Film | Scenes and techniques |
|---|---|
| RUNOUT | [1. Colour in the decay of a note](#diffraction) · [2. From city to groove](#groove) · [4. Skipping empty space above the roofs](#traversal) |
| MINAMO | [3. Straightening a reflection with two strikes](#basin) |
| FLYBACK II | [5. The ridgeline in REAL](#ridge) · [6. The last byte in 4K ROAD](#road) · [7. Twinkling stars in NIGHT](#stars) · [8. Precomputing the city for 120 Hz](#optimized) |

[Comparison inputs and SHA-256 hashes](#inputs)

<a id="diffraction"></a>

## 1. RUNOUT　Colour in the decay of a note

Tilt a record and bands of colour sweep across the surface. RUNOUT approximates this effect with light reflected from 16 neighbouring ridges at three wavelengths, 625, 535 and 460 nm. Where the crests of the waves line up, the reflection brightens. Where crests meet troughs, it dims.

The score sets the timing. For each of three voices we find the time since the last note began and calculate `exp(−3.5 × seconds)`. The value peaks at the onset and falls as the note decays. These three values and a slow drift shift the phase of the wave returning from each ridge.

**Pixels that share a reflection direction can share the calculation.** On the M5 rendering path, the phase for a single ridge takes the form `a·u + b·v + p(t)`, where `u` and `v` describe direction. We prepare the horizontal factor at startup and fold the time and note controls into the vertical factor. The sum over 16 ridges then takes three steps.

1. `aperture` places a cosine and a sine side by side for each ridge, giving 32 components.
2. `propagate` multiplies a 64×32 matrix by a 32×64 matrix to recover the real and imaginary parts of the wave. It uses 16-bit floating-point inputs and 32-bit accumulation.
3. `irradiance` converts the sum of the squares of those two parts into brightness. Each pixel on the record looks up its reflection direction in the resulting 64×64 colour table.

In 32 paired trials on an M5, median GPU time for one table was **24.58 µs** for a direct sum and **19.10 µs** for the matrix version. The largest absolute difference between the matrix result and the CPU reference was 0.000523. These timings cover the table update alone. Changing the table dimensions or the ridge count calls for another paired test.

[Note timing](../demos/runout/src/score.c) · [Reference equations](../demos/runout/src/optics.reference.h) · [Fixed factors](../demos/runout/src/optics.m) · [Three GPU passes](../demos/runout/src/optics.metal)

<a id="groove"></a>

## 2. RUNOUT　Pulling back from the city to the groove

**From 60 seconds, follow the rooftops beneath the stylus.** As the camera pulls back, a street lined with buildings narrows into a line on the record.

![Sixteen frames from 60.000 to 66.200 seconds. The camera rises out of the street to reveal the stylus and the record.](figures/runout-reveal.png)

*Read from left to right, top to bottom. These are SDR frames from the CPU reference renderer. A [separate screening test](measurements.md) measured display intervals.*

The stylus tip ties the two coordinate systems together. The dive and the pullback share a contact point of `(1.905, 0, 0.389)` and a scale of `0.0075`. Walking across the street changes the radius. Walking along it traces an arc. A small radial correction with angle makes the street follow a spiral.

At a low viewing angle, taking the distant horizon as the reference bends the outlines of nearby buildings. We start with a tangent plane close to the camera and ease into the disc coordinates as the camera rises. From 62.2 to 68.1 seconds the building height multiplier falls from 1 to 0.072. To decide whether the stylus or a rooftop is closer, we convert distances through the city back to the units of the record.

The fine movement of the grooves comes from **the finished stereo mix**. At build time we split each 48 kHz channel into blocks of 1,500 samples and take the root mean square of each block. Square-root compression preserves the faint scratches. Eight bits per channel give 2,560 pairs for the 80-second piece. The difference between channels shifts the groove pattern. This gives the same score two visual roles. Note onsets drive diffraction in section 1, while stereo levels shape the grooves here.

[Engraving the mix](../demos/runout/tools/engrave.c) · [`recordFace` and `reveal`](../demos/runout/src/scene.metal)

<a id="basin"></a>

## 3. MINAMO　Why two strikes straighten a reflection

At about 58 seconds, the reflections of 74 overhead lights spell **MINAMO**. At 60 seconds a single strike on the left rim breaks the word apart. The setup for that moment begins at 40 seconds.

![At 50.125 seconds, the warm reflection in the centre runs straight down the upper image and bends sideways in the lower one.](figures/minamo-unison.png)

*At 50.125 seconds. The top image uses paired strikes. In the bottom image, every paired strike from 40 seconds onward goes to the left rim with the same total force.*

The 120 BPM score has 165 strike times, 32 of them paired. Timing, position and force on each side feed both the 12 damped oscillators that produce the metallic sound and the 16×24 wave components of the surface. The model assumes a 30×48 cm basin with water 48.831 mm deep. At that depth, the second mode across the width completes a cycle in one beat, or 0.5 seconds.

For strikes at mirror-image positions with strengths `L` and `R`, the input to transverse mode `m` is proportional to `L + (−1)^m R`. When the strengths match, the input to every odd mode cancels. Earlier disturbances decay and symmetric waves remain. That is why **the reflection can run straight down the centre while the water keeps moving**.

At 11 times from 46 to 56 seconds, we isolated the warm central reflection in uncompressed 1280×720 frames. For each frame we found its centre of brightness on each row and took the root mean square of the offsets from the image centre. The average across frames was **0.0004 px** for paired strikes and **6.73 px** for left-only strikes. This test measures image symmetry. We did not assess physical accuracy against a real basin or listen to the sound in this test.

[Shared score and synthesis](../demos/minamo/src/music.h) · [Wave model](../demos/minamo/src/wave.h) · [Reflections](../demos/minamo/src/scene.metal)

<a id="traversal"></a>

## 4. RUNOUT　Skipping empty space above the roofs

During the pullback, a single viewing ray can cross several city blocks before it gets low enough to touch a roof. Testing every building on the way down wastes time.

We checked 12 blocks near the camera. There are no bridges in this patch and every roof is at or below height 6. While a descending, forward-moving ray stays inside the patch and above 6.002, the code can account for up to two crossings on each horizontal axis in one step. Those crossings still count towards the 45-step limit, so the ray stops at the same range.

**We checked the image, the rendering time and the display intervals separately.** Both versions ran on an M5 at 3024×1701 with the same camera, reflections, diffraction and extended dynamic range (EDR) settings.

| Test | Results for 1.0.4 and 1.0.5 |
|---|---|
| Pixel comparison | We compared the last frame from each version at 31 times. All four RGBA channels matched bit for bit across 159,458,544 pixels. |
| Offscreen GPU time | We alternated versions for eight runs each at 21 points in the pullback. The number of points with a median above 8.333 ms fell from seven to zero. |
| Presentation at 120 Hz | In one screening per version, pullback intervals over 12.5 ms fell from two to zero. The longest of 2,389 pullback intervals in 1.0.5 was 8.334 ms. |

Version 1.0.5 also skips some intersection tests on the stylus assembly. The comparison includes both changes. GPU time rose slightly at six points from 63.5 seconds onward, and late intervals in the opening rose from zero to four in the screenings. The screenings used different audio outputs, and the cause of the opening delays remains unknown.

Changes to roof heights, bridges, the camera or rounding order warrant a fresh check of the bounds and the pixel comparisons.

[`intersectCity` and `revealCellVisible`](../demos/runout/src/scene.metal) · [Full screening results including the opening](measurements.md)

<a id="ridge"></a>

## 5. FLYBACK II REAL　Putting a floating peak back on the ridge

Around 42 seconds, the aircraft banks and a mountain range comes into view. In an early version, part of the ridgeline hung in mid-air. The cause was the way we chose where to sample the terrain.

![The harbour at 42 seconds in REAL 2.1 above and 2.2 below, with the mountains visible through morning mist.](figures/real-ridge.png)

*Top, 2.1. Bottom, 2.2. Both use the same route, field of view and sun direction. This comparison shows the combined changes to terrain, light and mist.*

The prototype used the vertical clearance between a ray and the ground to choose how far to advance. A higher ray could hit a narrow peak while the ray just below it stepped right over the same peak. That left sky underneath the mountain.

The solution was to **sample the same horizontal distances for all rays looking in the same compass direction**, regardless of elevation. In city blocks, the distances are `64 + i × (1.68 + 0.09 × i)` for `i` from 0 to 70. When a ray first enters the terrain, four rounds of bisection narrow the crossing interval to one sixteenth of its original width.

A very narrow peak can still fit between samples. After changing the terrain or field of view, we check the turn from 38.4 to 46.4 seconds for gaps and flicker. Version 2.3.0 keeps the 2.2 shader and changes the music from FIRST LIGHT to PRESSURE LINE.

[`skyline` in REAL 2.2](../demos/flyback2/real-2.2/src/scene.metal) · [The same implementation in REAL 2.3.0](../demos/flyback2/real-2.3/src/scene.metal)

<a id="road"></a>

## 6. FLYBACK II 4K ROAD　One byte to spare

Here, 4K sets a **4,096-byte limit on the entire ZIP**. The flight lasts 80 seconds at 1920×1080, with a 150 BPM score, a reflective road, a pass under a bridge and a rolling dive.

![The eight characters of the FlyBack2 logo above a road reflecting city lights and glowing rings.](../gallery/flyback2-4k-road.png)

The city blocks, camera and lane markings all use the same curve. To draw the reflection we trace the same city again, folding the height coordinate at the road surface. Each of the eight title characters occupies a 5×6 grid. One 30-bit integer holds a glyph, and the shader reads the bit at the pixel's position.

The first draft left too much space on either side of the lowercase “l”. Closing that gap by three cells and joining thin strokes in the “y” and “B” added four bytes to the compressed launcher. Shortening the app identifier held the increase in the ZIP to a single byte.

The host, synthesizer and shader together take 7,064 bytes of source. We tried 155 compression settings and counted the unpacking code in every comparison. LZMA1 produced a 3,736-byte launcher. The smallest XZ launcher took 3,754 bytes.

| Inside the ZIP | Bytes |
|---|---:|
| Compressed source | 3,542 |
| Launcher shell script | 194 |
| Compressed `Info.plist` | 63 |
| ZIP headers and directory | 296 |
| **Total** | **4,095** |

That leaves one byte. The trade-off comes at launch, when the Mac unpacks and compiles the source each time. Playback requires a compiler and the macOS SDK. Repacking can change the archive overhead, so we use the original release ZIP for size comparisons.

[Drawing the title and road](../demos/flyback2/4k-road/src/scene.metal) · [Compression and packaging](../demos/flyback2/4k-road/build.py)

<a id="stars"></a>

## 7. FLYBACK II NIGHT　Keeping stars in place as they twinkle

Over the canal, the street lights take centre stage. As the aircraft climbs above the buildings, a few stars emerge. Each has a fixed direction on the celestial sphere, so the whole sky stays together through a roll.

![Draft on the left and final frames on the right. The rows show the canal, the climb and the moon over the sea.](figures/night-stars.png)

*The change in star size and density is easiest to see in the middle row, during the climb.*

We project the hemisphere onto a plane using an equal-area mapping and assign a position and colour to each candidate star on a grid. Fainter stars appear offshore and at altitude. Near the horizon and the Moon we suppress them. Three waves with different periods and phases vary each star's brightness while leaving its position fixed.

The first draft looked crowded. We reduced the point-width parameter from 0.00066 to 0.00035 radians and removed the halo. To check the effect we rendered a second copy of each version with **only the stars switched off**.

The CPU reference renderer used 1920×1080, four samples per pixel and a zero-degree shutter angle. We marked pixels where the green channel changed by at least eight code values and grouped adjacent pixels, including diagonal neighbours. At 35.2 seconds during the climb, the number of groups fell from **287 to 23** and the largest shrank from 62 pixels to 12. Over the canal at 1.6 seconds the count fell from 66 to one. These are clusters in a difference image. How many stars a viewer can pick out also depends on resolution, video compression and viewing conditions.

[Star placement and twinkling in `stars`](../demos/flyback2/night/src/scene.metal)

<a id="optimized"></a>

## 8. FLYBACK II REAL and NIGHT　Building the city once for 120 Hz playback

As the aircraft passes under a bridge, the traffic and reflections on the water keep moving. The shape of the bridge stays the same throughout the flight. NIGHT 3.3.0 and REAL 2.3.1 use this distinction to cut the work each frame requires.

### NIGHT　Build the bridge once and animate the traffic and water

[At startup](../demos/flyback2/night-3.3.0/src/city.h), the GPU builds a grid of 256 × 320 city blocks. The [`makeCity` kernel](../demos/flyback2/night-3.3.0/src/scene.metal) records the maximum height of each block and the start and end of its list of parts. A ray passing above the block can skip every part inside it. Within a block, a ray that misses the box enclosing a group of parts can skip that whole group.

When a ray grazes a railing or two surfaces lie at almost the same distance, rounding alone can change which one appears in front. For those rays the shader repeats the intersection tests in their original order. Reflections need to move with the aircraft, so the shader still computes them every frame, along with traffic, signals and waves.

### REAL　Where sunlight meets shadow and clouds break up

REAL builds the city the same way. It also [projects the city along the direction of sunlight](../demos/flyback2/real-2.3.1/src/light.h) onto a 1024 × 512 grid. Each cell records a range where the buildings leave the light path clear and a range where they guarantee shade. Where the table leaves the answer open, as it can along a roofline, the shader traces a ray towards the sun. A separate depth map controls the sunlight in the morning mist.

[The cloud shader](../demos/flyback2/real-2.3.1/src/scene.metal) indexes its 3D noise grid with `x + 163y + 59z`. Since `163 = −14 + 3 × 59`, the 2D coordinates `(x − 14y, z + 3y)` yield the same index. The [red and green channels of a texture](../demos/flyback2/real-2.3.1/src/weather.h) hold values from neighbouring heights. The GPU interpolates four points in the horizontal plane, then the shader blends the two heights.

Storing values at 16-bit precision and interpolating them introduces small errors. Near a break in the clouds, a small difference can change the outline. Within 0.004 of the threshold the shader goes back to the original eight corners of the grid cell. The centre of the same texture stores terrain heights. When a ray approaches a mountainside, the shader checks it against the original terrain function. Changing the route, wind or sun calls for another check of table coverage and flicker at edges.

### REAL　When a window is smaller than a pixel

Up close, the shader draws the depth of the sill and ceiling. Groups of four adjacent windows share settings for blinds and interior lights. As the aircraft moves away, the shader gradually switches to computing colour from the fraction of a pixel covered by frames, beams and blinds. We also changed the glass colours and interiors intentionally for this edition.

### Timing the flight to the music

Both apps use the start of audio output as their time origin. They calculate where the music will be at the next scheduled display update. [NIGHT](../demos/flyback2/night-3.3.0/src/main.m) draws the view from the aircraft’s position and orientation at that time. [REAL at 120 Hz](../demos/flyback2/real-2.3.1/src/main.m) renders up to 96 frames ahead and copies the appropriate frame to the display surface. After a long delay it skips expired frames to catch up with the music.

At 120 Hz each refresh takes about 8.33 ms. A frame can be ready while its transfer waits for the GPU to finish rendering another frame. REAL keeps the full image coordinates but submits the left and right halves separately, each at 960 × 1080. This gives the GPU a chance to copy a completed frame between halves. Storing 96 images at 1920 × 1080 takes about 759 MiB for the pixels alone, plus memory for the city and cloud tables. Both apps keep the default 1080p resolution fixed and render each frame without interpolating between images.

**A frame can finish rendering and still reach the screen late.** On an Apple M5, one of three REAL runs and the single NIGHT run displayed every submitted frame with no interval longer than 12.5 ms. A different display or power setting calls for a fresh check of presentation times.

### GPU time and image quality on an Apple M5

We rendered 46 points along each route offscreen in 1920×1080 SDR, with 20 runs per point. Taking the median of the 46 per-point medians, REAL went from 17.759 ms in 2.3.0 to 7.018 ms in 2.3.1. NIGHT went from 7.244 ms in the 3.2.0 comparison build to 4.685 ms in 3.3.0.

In a separate test at 320 points, rendering REAL 2.3.1 in halves matched rendering it in one pass pixel for pixel. The comparison with 2.3.0 included changes to the materials and exceeded the one-level tolerance. For NIGHT, 115 of 663,552,000 pixels differed from 3.2.0, each by one level.

[Measurements and display intervals (Japanese)](measurements.md#optimized) · [SHA-256 hashes of the comparison ZIPs](measurements.md#zip-hashes)

### Keeping the signed ZIP small

Generating the city at startup keeps the geometry tables out of the ZIP. The build strips comments and whitespace from the Metal source and shortens selected names in REAL. We compared standard compression with a version that starts new DEFLATE blocks at runs of zeros and at boundaries around shader text and the code signature.

We combined three compiler settings for the host app (`-O2`, `-Os` and `-Oz`) with different compression settings. That gave us 18 candidates for [REAL](../demos/flyback2/real-2.3.1/build.py) and six for [NIGHT](../demos/flyback2/night-3.3.0/build.py). We built each candidate twice, verified matching hashes and chose the smallest ZIP after signing. Both used `-Oz` and custom block boundaries. The final ZIPs weigh 93,478 bytes for REAL and 120,000 bytes for NIGHT.

<a id="inputs"></a>

## Comparison inputs and SHA-256 hashes

Links open the release ZIPs or source files. The three entries without links identify experimental inputs kept in the production workspace. The [file list](../SHA256SUMS) includes hashes for the figures.

| Section | Input | SHA-256 |
|---|---|---|
| 1 | [RUNOUT matrix pass](../demos/runout/src/optics.metal) | `0071d32c6a9a2b1944dc8dfabea169e1702fe5994d29d37c84f9d70751c9164c` |
| 1 | RUNOUT direct sum | `17a3f4df7f0170f24e942568b553aa83bb1631cc35bfb8dc0f602bd9274e12dc` |
| 2, 4 | [RUNOUT 1.0.5 ZIP](../releases/runout/RUNOUT-1.0.5.zip) | `bb5297fbb3a4e7654dd788aede6be8c012b7be237c5430a05d6d0184fe48278f` |
| 3 | [MINAMO 1.0 ZIP](../releases/minamo/MINAMO-1.0.zip) | `4c31148c7972e46d78463ddc343266f9651520928d0ecd825f53f5c587a0adf1` |
| 3 | MINAMO left-only score | `78a903687c5d61d6e3ab777f0e11d9ba1a39e1bffcd6e58df543b002f36de433` |
| 4 | [RUNOUT 1.0.4 ZIP](../releases/archive/runout/RUNOUT-1.0.4.zip) | `bc7ac17f79e57319ee8d57d15c94f4255a3544c861eb32ec2f136af67c5c08ed` |
| 5 | [REAL 2.1 shader](../demos/flyback2/real-2.1/src/scene.metal) | `8a7a76a8d325df6700203f4a158d92f3be85261793037156a6ba1a9e41471aaa` |
| 5 | [REAL 2.2 and 2.3.0 shader](../demos/flyback2/real-2.2/src/scene.metal) | `c81b1d2a7335e481f782b6206394de7255f20034fd9cef9c330bcd0e6c0ac8f9` |
| 6 | [4K ROAD ZIP](../releases/flyback2/4k-road/FLYBACK2-4K-ROAD.zip) | `da53ec45cb8347f93862c4ef4f0e3ab4fbadc40838f134b401dfc93e4cd1f5ef` |
| 7 | NIGHT draft shader | `deb29427911724ccd0a1f8b55b9976ba93e2d929a0f0c5c6adf4a88aef22550e` |
| 7 | [NIGHT 3.1.0 final shader](../demos/flyback2/night/src/scene.metal) | `3f9a8dd52c57a9076fb20da92c25f10380820b11f7f250fb96f732d90aae09bf` |
| 8 | [REAL 2.3.1 1080p ZIP](../releases/flyback2/real-2.3.1/FLYBACK2-REAL-2.3.1-1080p.zip) | `cb561395e82e63a0fe65336d245de91c963a4488dafce3b9569f26fcc500d443` |
| 8 | [NIGHT 3.3.0 1080p ZIP](../releases/flyback2/night-3.3.0/FLYBACK2-NIGHT-3.3.0-1080p.zip) | `5db8dd2100848f436c7e45e96f11317733f48d5abcb8fa6f92458eacc5d4c4c6` |

[日本語](implementation.ja.md) · [Back to all films](../README.md)
