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

## Languages

The app supports English, French, German, Spanish, Japanese, Korean, Simplified Chinese and Traditional Chinese. Settings → Language follows iOS by default. Choosing a language changes the app immediately and preserves saved scene names, the device region and the user's 12- or 24-hour clock preference. Siri, Control Center and the Home Screen use the language selected by iOS.

Run `ruby tools/validate-localizations.rb` to check the app and control extension tables, including format arguments and Siri phrases. After adding a locale, run `xcodegen generate` to include its resources in both targets.

## Implementation map

- `DriftNoise/Audio/` — AVAudioEngine, procedural DSP, timer and system audio handling.
- `DriftNoise/Purchases/` — RevenueCat configuration, offerings, purchase, entitlement and restore.
- `DriftNoise/Models/` — sound definitions and SwiftData saved scenes.
- `DriftNoise/Views/` — onboarding, listen, sounds, studio, timer, saved, paywall and settings.

Six noise colors are generated locally at a canonical 48 kHz. Nature and Places use declared, licensed field recordings with a quiet procedural identity layer; attribution and source hashes live in the audio manifest. `tools/validate_audio_manifest.sh` runs as a build-phase license gate and rejects undeclared generators or recordings.

## Verification

- Debug unit/UI test suite: 32 passed, 0 failed and 0 skipped on iPhone 16 Pro / iOS 18.2.
- Release simulator build: passed with the audio-manifest gate enabled.
- Generic iOS Device Release build: passed for arm64 with signing disabled; signing/archive still requires the owner's Apple team.
- Visual QA: iPhone 16 Pro, iPhone SE, iPad Pro, Simplified Chinese and accessibility XXXL Dynamic Type.
- Release playback profile with display output disabled: 6.3% CPU and 33 MB physical footprint.
- Continuous playback smoke test: 20 seconds with live procedural mixing and no crash.

See `Product/Implementation-QA/README.md` and its contact sheet for the evidence index.
