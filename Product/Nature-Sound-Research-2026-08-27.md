# Nature sound expansion research — 2026-08-27

## Decision

Add four field-recorded scenes whose identities remain clearly different from
the existing rain, thunder, ocean and wind library:

1. Summer Night — crickets and insects in real night woods.
2. Forest Stream — continuous shallow water over stones.
3. Warm Campfire — distinct wood crackles and ember bed.
4. Morning Forest — a real dawn chorus with varied birdsong.

Frogs and a night pond remain a later candidate because their use case overlaps
Summer Night and the first expansion should favor unmistakable differences.

## Current-market evidence

- Rain Rain's App Store description labels its current weekly popular sounds
  and includes campfire and slow stream alongside several rain variants.
  <https://apps.apple.com/us/app/rain-rain-sleep-sounds/id478687481>
- White Noise by TMSOFT lists camp fire, crickets, frogs, a flowing stream and
  jungle ambience in its example catalogue.
  <https://apps.apple.com/us/app/white-noise/id289894882>
- White Noise Deep Sleep Sounds lists forest creek, forest birds and forest
  crickets as named scenes.
  <https://apps.apple.com/us/app/white-noise-deep-sleep-sounds/id1083248251>
- Soothing Sleep Sounds organizes real long recordings into rivers and streams,
  crickets and insects, frogs, fire and birds.
  <https://apps.apple.com/us/app/soothing-sleep-sounds/id880195209>
- BetterSleep's App Store editorial text calls out crackling campfires and
  morning birds among its sound experiences.
  <https://apps.apple.com/us/app/bettersleep-relax-and-sleep/id314498713>

This is category-frequency evidence, not a claim about competitor revenue or
the absolute popularity order of individual recordings.

## Selected recordings

All four bundled recordings are CC0 1.0 and may be used commercially. Source
preview and processed-file hashes are registered in
`Product/Audio-Generation-Manifest.json`.

| Scene | Author and source | Why selected |
| --- | --- | --- |
| Summer Night | widgetstudios, [Night Woods](https://freesound.org/people/widgetstudios/sounds/532301/) | 3:27 stereo real woodland recording with a stable insect bed |
| Forest Stream | BurghRecords, [Gentle Stream](https://freesound.org/people/BurghRecords/sounds/446019/) | 1:03 stereo stream recording with clear moving-water identity |
| Warm Campfire | Spandau, [campfire.wav](https://freesound.org/people/Spandau/sounds/40699/) | 3:56 native 48 kHz stereo field recording; the stable 3-minute middle has a continuous ember bed and far fewer hard, clustered transients than the previous short source |
| Morning Forest | SamsterBirdies, [Dawn chorus](https://freesound.org/people/SamsterBirdies/sounds/578523/) | 4:01 stereo field recording made with a Tascam DR100 MKIII |

## Audio acceptance target

- Master each bundled scene to approximately -20 LUFS with true peaks around or
  below -3 dBTP; preserve wider natural dynamics where needed.
- Calibrate runtime scene gain so a default single ambient layer lands near the
  perceptual output of a default single noise-colour layer.
- Keep real stereo information. Do not replace an identity with generated noise.
- Use equal-power loop overlaps and randomized safe starts for stable textures.
- Validate duration, hashes, loudness, runtime RMS and visual/source coverage.

## Playback-quality correction

- The first 60-second campfire source produced 671 sharp 20 ms transient windows and a 0.326 zero-crossing rate after mastering, which could sound like repeated playback stalls at runtime gain.
- The replacement 180-second excerpt measures a 0.019 zero-crossing rate and about 45 comparable sharp transient windows while preserving real stereo flame and ember detail.
- Distant Thunder now uses the 235–335 second source excerpt: the first clear low-frequency rumble arrives around 2–6 seconds, with five recognizable storm clusters and no roughly 30-second rain-only opening.
- Nature library order puts broadly popular steady sounds first: Rain, Ocean, Thunder, Campfire, Stream, Summer Night, Morning Forest and Wind.
