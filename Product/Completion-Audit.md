# Drift completion audit

Date: 2026-08-27

This audit separates implemented, directly verified work from launch tasks that require the owner's App Store/RevenueCat accounts or physical hardware.

## Objective evidence

| Requirement | Authoritative evidence | Status |
|---|---|---|
| New Documents directory | `/Users/daemonzhao/Documents/DriftNoise` exists; the former staging directory is absent | Complete |
| Design, PRD and Spec moved together | `Product/Design`, `Product/Docs/Product-Requirements.md`, `Technical-Spec.md`, `UI-Design-Spec.md` | Complete |
| Full iOS implementation | SwiftUI app target plus Audio, Models, Purchases, Shortcuts, Views and Diagnostics modules | Complete locally |
| RevenueCat based payment | RevenueCat 5.85.0; configured lifetime Offering and entitlement; purchase/cancel/pending/restore/revocation flows; serialized foreground refresh | Code and account configuration complete; physical Sandbox acceptance pending |
| Reference `puzzle_ios` safely | Adopted early configuration, authoritative current CustomerInfo refresh, operation serialization and stale-response ordering; did not copy its app-specific SDK key or entitlement | Complete |

## Product coverage

| Area | Implemented behavior | Verification |
|---|---|---|
| Sound catalog | Six distinct procedural noise colors plus eight Nature and three Places CC0 field recordings; three free noise colors and Soft Rain | Six-color spectral fingerprint tests, 17-source render tests, recording-duration checks and screenshots |
| Locked preview | Marked Pro sounds preview for 30 seconds, fade out, never mutate or save the active mix, and never restart playback after Timer completion | UI preview start/stop plus Timer/preview race test; AppModel isolation |
| Studio | Up to three layers, replace/remove/undo, mute, per-layer volume, Pro tone/warmth/width, master volume, Cancel rollback | DSP smoothing/mute/topology tests; Studio screenshot |
| Timer | Presets, exact end time, end of day, one-minute custom duration, Pro custom fades, continuous-clock fade, cancel, relaunch recovery and immediate Play Last; an offline-expired timer suppresses launch auto-play | Timer fade/cancel/recovery, offline-expiration, persistence and premium continuation tests |
| Saved scenes | Recommended/recent/custom scenes, one free slot, update/save-as-new/replace, rename/duplicate/delete/undo | SwiftData payload, legacy migration and scene navigation tests |
| Unknown future sounds | Unknown source ID is retained as an unavailable layer and can be replaced in Studio | Decode/round-trip placeholder test |
| System audio | Background playback, Now Playing 2.0, play/pause/stop, previous/next saved scenes, AirPlay, route/interruption/media-reset handling and iOS 18 Control Widgets | Remote navigation, interruption/media-reset ordering, background UI flow, simulator playback smoke and source inspection |
| Shortcuts | Pro intents for built-in presets and dynamically queried user-saved scenes | Request round-trip and premium continuation tests; AppIntents build metadata |
| Entitlement safety | Cached lifetime access, current foreground refresh, stale-result rejection, pending purchase retention and authoritative Free downgrade | Purchase policy/configuration and Pro-scene downgrade tests |
| Accessibility/localization | English and Simplified Chinese, Dynamic Type, Reduce Motion, accessible state text and 44-point controls | iPhone SE, iPad and XXXL screenshots; UI tests; plist lint |
| Audio licensing | App-owned DSP for six noise colors; eleven hash-registered CC0 1.0 field recordings | Build-phase manifest gate validates all six generators, eleven files and exact processed hashes |

## Verification result

- Full automated suite: 96 passed, 0 failed, 0 skipped (75 unit/integration/DSP and 21 UI; plus the two-test iPhone SE targeted run and four asset-optimization targeted UI reruns).
- DSP: 60-second fixed-seed Welch/FFT ordering, distinct calibrated three-band fingerprints for all six colors, plus finite sample, RMS, DC offset, peak, mute ramp and rapid topology checks.
- Release simulator build: passed with the audio-manifest build gate.
- Generic iOS Device Release build: passed for arm64 with code signing disabled; App Intents metadata was generated for the device product.
- Release static analysis passed; a 500-change renderer stress test passed under Thread Sanitizer without a reported data race.
- A fresh iPhone 16 Pro / iOS 18.2 simulator install survived 11 consecutive cold launches with automatic playback; every launch persisted `audio.graph_configured` and `audio.played attempt=1`, and no DriftNoise crash report was generated.
- Release playback, display output disabled: 6.3% CPU and 33 MB physical footprint (33 MB peak).
- Visual QA: iPhone 16 Pro, iPhone SE, iPad Pro, Light/Dark, Simplified Chinese and Accessibility XXXL; photographic Nature/Places screenshots retained in `Product/Implementation-QA`.

## Remaining physical acceptance

These cannot be truthfully verified from source code or a simulator:

1. Run Apple Sandbox purchase, cancellation, Ask-to-Buy pending, restore, offline entitlement and refund/revocation cases.
2. Run Lock Screen, AirPlay, wired/Bluetooth removal, real phone/Siri interruption and VoiceOver on physical devices.
3. Complete the eight-hour locked playback and Timer/fade runs on two physical devices.

The currently paired iPhone 12 Pro Max was reported as unavailable during this audit, so these hardware gates remain intentionally unchecked. iCloud sync is explicitly deferred and is not part of this release.
