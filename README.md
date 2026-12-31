# Drift — Offline Noise Studio for iOS

Drift is a SwiftUI white/pink/brown noise app with a procedural three-layer audio engine, sleep timer, saved scenes, background playback, remote controls, and a RevenueCat-powered one-time Pro unlock.

## Open and run

1. Open `DriftNoise.xcodeproj` in Xcode 26 or newer.
2. Select the `DriftNoise` scheme and an iOS 17+ simulator/device.
3. Build and run.

The project file is generated from `project.yml`. After changing the project definition, run:

```sh
xcodegen generate
```

## RevenueCat setup

The checked-in build uses Drift's app-specific RevenueCat public SDK key. RevenueCat management credentials remain outside the repository.

1. Create the non-consumable App Store Connect product, for example `com.daemonzhao.driftnoise.pro.lifetime`.
2. Add it to the RevenueCat entitlement displayed as `Drift Pro` with SDK identifier `drift_pro`.
3. Put it in the current RevenueCat offering, preferably with a package identifier containing `lifetime`.
4. Set the Xcode build setting `REVENUECAT_API_KEY` to Drift's `appl_…` public SDK key.
5. Keep `REVENUECAT_ENTITLEMENT_ID` aligned with the entitlement's SDK identifier (`drift_pro`).
6. Verify purchase, cancellation, pending, restore, refund/revocation and offline cached-entitlement cases in RevenueCat sandbox.

The `puzzle_ios` public key is deliberately not reused: RevenueCat SDK keys and entitlements are app-specific.

## Product materials

- `Product/Docs/` — PRD, technical spec, UI design spec and acceptance traceability.
- `Product/Design/` — interactive HTML design, visual QA notes and reference screenshots.

## Implementation map

- `DriftNoise/Audio/` — AVAudioEngine, procedural DSP, timer and system audio handling.
- `DriftNoise/Purchases/` — RevenueCat configuration, offerings, purchase, entitlement and restore.
- `DriftNoise/Models/` — sound definitions and SwiftData saved scenes.
- `DriftNoise/Views/` — onboarding, listen, sounds, studio, timer, saved, paywall and settings.

## Languages

The app supports English, French, German, Spanish, Japanese, Korean, Simplified Chinese and Traditional Chinese. Settings → Language follows iOS by default. Choosing a language changes the app immediately and preserves saved scene names, the device region and the user's 12- or 24-hour clock preference. Siri, Control Center and the Home Screen use the language selected by iOS.

Run `ruby tools/validate-localizations.rb` to check the app and control extension tables, including format arguments and Siri phrases. After adding a locale, run `xcodegen generate` to include its resources in both targets.

## Audio

Six noise colors are synthesized locally at 48 kHz. Each of the fourteen Nature and Places tracks combines a CC0 field recording and a scene-specific layer generated with OpenAI Sound. All playback is offline. Settings → Audio Licenses links to the field recordings. The build checks master filenames and hashes against [the audio manifest](Product/Audio-Generation-Manifest.json).

## Remastering the ambience

The checked-in AAC files are ready to play. The offline mix tool needs Python 3, NumPy and FFmpeg only when remastering. It reads the pre-mix field masters and manifest at the revision in `policy.fieldSourceRevision`, plus the original Sound WAVs named by scene ID. Keep the WAVs outside the app target. The field recording license only covers the field layer.

```sh
python3 tools/mix_ambient_audio.py FIELD_DIR SOUND_DIR OUTPUT_DIR
```

Use a fresh output directory. The script retains the long field bed, crossfades the shorter details, controls isolated transients, and measures the encoded masters. Review the full tracks and their loop joins before updating bundled files, measured levels and SHA-256 values together. Check scene calibration through the renderer too, since its tone, width and gain settings affect playback.

## Verification

Run the complete local verification gate with an available simulator ID:

```sh
xcrun simctl list devices available
tools/verify-local.sh --destination 'platform=iOS Simulator,id=DEVICE_ID'
```

The gate validates app, Control Widget and App Shortcuts localizations, audio
provenance, audio quality, and all Debug unit/UI tests. It regenerates the Xcode
project first so newly added regression tests are included. Logs and the
`Tests.xcresult` bundle are saved under `build/verification/`.
