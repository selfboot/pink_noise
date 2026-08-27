# Ambient Scene Artwork

As of the build after 1.0.0 (9), each ambient scene uses an original photorealistic landscape generated with the built-in OpenAI image-generation workflow. No third-party stock image or trademarked visual is bundled.

The original scenes were generated at 1536×1024. The eleven App-bundled derivatives are stored as high-quality 1280×853 JPEGs in `DriftNoise/Assets.xcassets`; the retained resolution covers the largest in-app card and Now Playing artwork without loading the larger masters at runtime:

- `AmbientRainPhoto`: a rain-beaded bedroom window at blue hour.
- `AmbientThunderPhoto`: a distant storm over a mountain valley.
- `AmbientOceanPhoto`: slow low-tide surf at twilight.
- `AmbientWindPhoto`: moonlit wind moving through meadow grass.
- `AmbientSummerNightPhoto`: night woodland meadow, stars and restrained fireflies.
- `AmbientForestStreamPhoto`: a shaded mossy stream over natural stones.
- `AmbientCampfirePhoto`: a small real wood fire in a dark forest clearing.
- `AmbientForestMorningPhoto`: mist and early sunlight in a quiet forest.
- `AmbientFanPhoto`: a quiet bedroom with an unbranded box fan.
- `AmbientTrainPhoto`: a night-train window and passing countryside lights.
- `AmbientCabinPhoto`: an overnight aircraft window, wing and cloud layer.

Runtime treatment:

- `AmbientSceneArtwork` applies separate saturation, contrast, brightness and gradient grading for light and dark appearance.
- The earlier SwiftUI `Canvas` scene remains behind every photo as a native fallback.
- Scene-specific `AmbientMotionLayer` effects remain independent: rain streaks, lightning, wave lines, wind paths, fireflies, stream ripples, embers, dawn motes, fan rotation, train light streaks and cabin cloud drift.
- Locked previews drive the previewed scene, not the previously selected ambient layer.

Generation constraints used for every master: photorealistic natural photography, calm sleep/focus mood, lower-third label space, no text, no logos, no watermark, no people, and no recognizable branded products.
