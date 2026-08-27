# Drift implementation QA

Date: 2026-08-26
Devices: iPhone 16 Pro, iPhone SE (3rd generation) and iPad Pro 11-inch simulators  
Runtime: iOS/iPadOS 18.2  
Xcode: 26.6  
Result: implementation build and local verification passed

## Automated evidence

- `xcodegen generate` completed and produced `DriftNoise.xcodeproj`.
- RevenueCat `purchases-ios` resolved at 5.85.0.
- Simulator build completed with `BUILD SUCCEEDED`.
- Release simulator build completed with no compiler diagnostics.
- Full automated suite executed 96 tests with 0 failures and 0 skips: 75 unit/integration/DSP tests and 21 UI flows. The conservative asset optimization also passed four targeted UI reruns for audio launch, nature selection and scene artwork.
- Release static analysis completed with `ANALYZE SUCCEEDED`; the 500-change renderer stress test also passed under Thread Sanitizer without a reported data race.
- The generated app installed and launched on the iPhone 16 Pro simulator.
- The build ran the audio-license gate: six procedural generators and eleven hash-registered CC0 field recordings.
- English and Simplified Chinese resources were present in the Release app bundle.
- The 1024×1024 App Store icon was verified as opaque RGB (no alpha channel).
- A 20-second automatic-play smoke run stayed active and showed live pause state in the centered bottom playback control.
- The 60-second fixed-seed Welch/FFT audit passed Brown/Pink/White/Blue ordering; a second three-band audit proved all six calibrated noise colors have distinct spectral fingerprints.
- Release playback with simulator display output disabled measured 6.3% CPU and 33 MB physical footprint (33 MB peak), below the 8% / 80 MB implementation budgets.

## Tested product surfaces

- Onboarding
- Listen in Light and Dark appearance
- Sounds library with six noise colors, eight nature sounds, three place sounds, free/Pro state and bidirectional swipe navigation between all three categories
- Studio with two free layers, Pro third layer, source replacement and smoothed gain/tone/warmth/width controls
- Layer mute/unmute, editable Studio master volume, Cancel rollback and update/save-as-new scene paths
- Timer presets, one-minute minimum custom duration, end-of-day and exact end-time modes, plus 1/5/10/20-minute monotonic fade
- Home Sound Character shortcuts plus a persisted Play Last timer routine
- Saved empty/recent state plus rename, duplicate, left-swipe delete, long-press delete, undo, repeated-source playback and persisted relaunch recovery paths
- Recommended scenes, one-scene free quota, repairable unknown-source placeholders and RevenueCat-revocation downgrade
- Pro Shortcuts for built-in and user-saved scenes plus Lock Screen previous/next scene commands
- Drift Pro lifetime paywall, pending purchase behavior and safe unconfigured state
- Settings, audio safety, route picker, interruption resume, diagnostics export, licenses, privacy and restore state
- Diagnostics retain a bounded 200-event local ring across relaunches so an intermittent physical-device recovery can still be exported after reopening the app
- Simplified Chinese, iPhone SE narrow width, iPad Pro and accessibility XXXL Dynamic Type; the home Sound Character controls switch to a reachable vertical layout at accessibility sizes

The implementation audit found and fixed an unstable DSP feedback path in Night Wind and Quiet Cabin that could produce non-finite samples. Source filters and output tone filters now have independent state; every source is covered by finite-output, non-silence and clipping tests.

The lifecycle audit found four recovery races. Engine/configuration or media-service recovery could previously restart audio before a phone/Siri interruption ended, a locked-source preview could restart playback after its sleep timer had already finished, a headphone disconnect during an interruption could later resume through the speaker, and an offline-expired timer could be overridden by launch auto-play. Recovery is now deferred until the interruption-ended event permits it, duplicate interruption-began events preserve the original intent, preview restoration follows the timer's latest gain and final stop, the optional privacy-pause setting cancels route recovery, and offline timer completion suppresses automatic launch playback. With privacy pause off, route removal follows iOS to the available output and repairs a stopped graph after the route settles; a direct Play command also retries a stale interrupted session instead of silently doing nothing. The immediate replay action is labelled Play Last rather than Tonight Again so it cannot be mistaken for a scheduled start.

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
- `sounds-expanded-nature.png`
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

## Physical-device acceptance still required

The App Store product and RevenueCat project are configured. Sandbox purchase/restore/revocation, lock-screen controls, route/interruption behavior and the two-device eight-hour run still require physical-device evidence; see `Product/QA-1.1-Device-Checklist.md`.
