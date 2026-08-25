# Ambient Scene Artwork

As of the build after 1.0.0 (9), each ambient scene uses an original photorealistic landscape generated with the built-in OpenAI image-generation workflow. No third-party stock image or trademarked visual is bundled.

The seven 1536×1024 masters are stored as high-quality JPEGs in `DriftNoise/Assets.xcassets` and total approximately 2.2 MB:

- `AmbientRainPhoto`: a rain-beaded bedroom window at blue hour.
- `AmbientThunderPhoto`: a distant storm over a mountain valley.
- `AmbientOceanPhoto`: slow low-tide surf at twilight.
- `AmbientWindPhoto`: moonlit wind moving through meadow grass.
- `AmbientFanPhoto`: a quiet bedroom with an unbranded box fan.
- `AmbientTrainPhoto`: a night-train window and passing countryside lights.
- `AmbientCabinPhoto`: an overnight aircraft window, wing and cloud layer.

Runtime treatment:

- `AmbientSceneArtwork` applies separate saturation, contrast, brightness and gradient grading for light and dark appearance.
- The earlier SwiftUI `Canvas` scene remains behind every photo as a native fallback.
- Scene-specific `AmbientMotionLayer` effects remain independent: rain streaks, lightning, wave lines, wind paths, fan rotation, train light streaks and cabin cloud drift.
- Locked previews drive the previewed scene, not the previously selected ambient layer.

Generation constraints used for every master: photorealistic natural photography, calm sleep/focus mood, lower-third label space, no text, no logos, no watermark, no people, and no recognizable branded products.
