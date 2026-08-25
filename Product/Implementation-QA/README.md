# Drift implementation QA

Date: 2026-08-25  
Devices: iPhone 16 Pro, iPhone SE (3rd generation) and iPad Pro 11-inch simulators  
Runtime: iOS/iPadOS 18.2  
Xcode: 26.6  
Result: implementation build and local verification passed

## Automated evidence

- `xcodegen generate` completed and produced `DriftNoise.xcodeproj`.
- RevenueCat `purchases-ios` resolved at 5.85.0.
- Simulator build completed with `BUILD SUCCEEDED`.
- Release simulator build completed with no compiler diagnostics.
- Full test suite executed 64 tests with 0 failures and 0 skips: 49 unit/integration/DSP tests and 15 UI flows.
- The generated app installed and launched on the iPhone 16 Pro simulator.
- The build ran the audio-license gate: six procedural generators and seven hash-registered CC0 field recordings.
- English and Simplified Chinese resources were present in the Release app bundle.
- The 1024×1024 App Store icon was verified as opaque RGB (no alpha channel).
- A 20-second automatic-play smoke run stayed active and showed live pause state in the centered bottom playback control.
- The 60-second fixed-seed Welch/FFT audit passed Brown/Pink/White/Blue ordering; a second three-band audit proved all six calibrated noise colors have distinct spectral fingerprints.
- Release playback with simulator display output disabled measured 6.3% CPU and 33 MB physical footprint (33 MB peak), below the 8% / 80 MB implementation budgets.

## Tested product surfaces

- Onboarding
- Listen in Light and Dark appearance
- Sounds library with six noise colors, four nature sounds, three place sounds, free/Pro state and bidirectional swipe navigation between all three categories
- Studio with two free layers, Pro third layer, source replacement and smoothed gain/tone/warmth/width controls
- Layer mute/unmute, editable Studio master volume, Cancel rollback and update/save-as-new scene paths
- Timer presets, one-minute minimum custom duration, end-of-day and exact end-time modes, plus 1/5/10/20-minute monotonic fade
- Saved empty/recent state plus rename, duplicate, left-swipe delete, long-press delete, undo, repeated-source playback and persisted relaunch recovery paths
- Recommended scenes, one-scene free quota, repairable unknown-source placeholders and RevenueCat-revocation downgrade
- Pro Shortcuts for built-in and user-saved scenes plus Lock Screen previous/next scene commands
- Drift Pro lifetime paywall, pending purchase behavior and safe unconfigured state
- Settings, audio safety, route picker, interruption resume, diagnostics export, licenses, privacy and restore state
- Simplified Chinese, iPhone SE narrow width, iPad Pro and accessibility XXXL Dynamic Type

The implementation audit found and fixed an unstable DSP feedback path in Night Wind and Quiet Cabin that could produce non-finite samples. Source filters and output tone filters now have independent state; every source is covered by finite-output, non-silence and clipping tests.

A persisted-crash audit reproduced a Saved custom scene containing two layers of the same ambient source. `NoiseRenderer` previously constructed dictionaries that required unique ambient kinds and layer IDs, causing a duplicate-key `SIGTRAP`; the mix had already been persisted, so every relaunch repeated the crash. Repeated sources are now supported, duplicate layer IDs and invalid numeric values are repaired at model/audio boundaries, corrupted scene payloads fall back safely, and an automated UI test verifies play, termination and unclean relaunch recovery.

The initial Timer render exposed an overlapping navigation title. It was removed, rebuilt, retested and the corrected screenshot replaced the original.

The Timer now supports either a duration or the next occurrence of a selected wall-clock end time. Absolute deadlines survive restoration, times already passed roll to the next day, and short timers cap the fade window so a one-minute timer starts at full volume instead of entering a five-minute fade immediately.

The Simplified Chinese pass exposed three custom-tab labels that bypassed localization. Those labels and other dynamic user-facing strings were corrected. The accessibility pass exposed a clipped subtitle and oversized fixed bottom chrome; the subtitle now wraps while player/tab chrome remains legible. The timer fade uses a transient runtime gain, so a partially faded value can never overwrite the listener's saved master volume.

## Screenshot evidence

- `onboarding.png`
- `onboarding-preference.png`
- `listen.png`
- `listen-dark.png`
- `listen-centered-playback-nav.png`
- `sounds.png`
- `sounds-nature.png`
- `sounds-places.png`
- `sounds-swipe-places.png`
- `sounds-nature-photographic-light.png`
- `sounds-places-photographic-dark.png`
- `studio.png`
- `timer.png`
- `timer-end-time.png`
- `timer-custom-one-minute.png`
- `saved.png`
- `saved-swipe-delete.png`
- `paywall.png`
- `settings.png`
- `sounds-zh-Hans.png`
- `listen-accessibility-xxxl.png`
- `saved-accessibility-xxxl.png`
- `listen-iphone-se.png`
- `sounds-iphone-se.png`
- `listen-ipad.png`
- `contact-sheet.png`

## External launch configuration still required

Real payment cannot be exercised until the owner creates Drift's App Store Connect non-consumable product and supplies Drift's RevenueCat `appl_…` public SDK key. The app intentionally does not reuse the `puzzle_ios` key.
