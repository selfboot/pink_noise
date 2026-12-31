# Drift Store & RevenueCat release checklist

## Required owner configuration

- [x] Confirm the final bundle identifier: `com.daemonzhao.driftnoise`.
- [x] Create the App Store Connect app record (`6804721972`).
- [x] Create the non-consumable lifetime product (`com.daemonzhao.driftnoise.pro.lifetime`).
- [x] Create and connect the RevenueCat project.
- [x] Create entitlement `Drift Pro`.
- [x] Attach the lifetime product to the entitlement and current offering.
- [x] Configure Drift's public RevenueCat SDK key.
- [x] Replace placeholder privacy and support links with the public repository policy and issue tracker.
- [x] Select Apple Development Team `4Z5Z5TE9EX` and validate signing.
- [x] Upload localized metadata, review notes and screenshots to App Store Connect.
- [x] Attach processed build 16 to App Store version 1.0.
- [x] Configure the app as free in 175 territories with manual release after approval.
- [x] Publish App Privacy: Purchase History; App Functionality + Analytics; not linked; no tracking.
- [x] Use Lifestyle / Music categories; the app has no medical-device features and does not trigger the regulated medical-device declaration.
- [x] Submit version 1.0 and the first lifetime in-app purchase together for review (`WAITING_FOR_REVIEW`, 2026-08-26).

## Sandbox acceptance

- [ ] Offering loads and displays the localized App Store price.
- [ ] Successful lifetime purchase activates `Drift Pro`.
- [ ] User cancellation leaves the paywall usable and shows no false error.
- [ ] Ask-to-Buy / pending purchase remains locked until entitlement delivery.
- [ ] Restore succeeds on a second installation with the same Apple ID.
- [ ] Empty restore explains that no active purchase was found.
- [ ] Refund/revocation removes Pro access after CustomerInfo refresh.
- [ ] App launch without network retains RevenueCat's valid cached entitlement.

## Device acceptance

- [ ] Two physical devices complete an eight-hour background playback run.
- [ ] Lock Screen play/pause updates immediately.
- [ ] At low device volume, unplug wired headphones and put both AirPods in their case. With default settings, the same mix continues on the available output and the sleep timer keeps counting down.
- [ ] Enable Pause Instead of Switching to Speaker. Repeat both removals during playback and during a preview. Confirm silence on the speaker, then verify a deliberate Play starts the original mix.
- [ ] Switch directly between two headphone outputs. Verify the same mix continues, the volume icon reflects the route and the Lock Screen pause command works.
- [ ] Disconnect headphones during a phone call or Siri interruption. Verify the app respects both the disconnect preference and the system's resume recommendation. Repeat with Resume after interruption turned off.
- [ ] Let a sleep timer expire during an interruption. End the call, reconnect headphones and foreground the app. Playback must remain stopped.
- [ ] Timer ends and fades correctly while screen is locked.
- [ ] VoiceOver and Dynamic Type complete the core playback and purchase flows.

## Completed local release gates

- [x] 75 unit/integration/DSP tests pass with zero failures and zero skips.
- [x] All 21 UI tests pass, including home quick controls, Play Last, expanded Nature selection, background/foreground restoration, timer relaunch restoration and Accessibility XXXL reachability.
- [x] Generic iOS Device Release static analysis succeeds with no analyzer warning.
- [x] Thread Sanitizer renderer stress test passes across 500 rapid topology/source changes with no reported data race.
- [x] Bounded local diagnostics persist the latest 200 technical events across app relaunches.
- [x] Release simulator build succeeds.
- [x] Generic iOS Device Release build succeeds for arm64 with code signing disabled.
- [x] Sixty-second fixed-seed Welch/FFT spectral audit passes.
- [x] Release simulator playback profile is within implementation budget: 6.3% CPU, 33 MB physical footprint.
- [x] Audio manifest declares six procedural generators and hash-validates fourteen offline mixes of CC0 field recordings and OpenAI Sound ambience.
- [x] English and Simplified Chinese localization files and PrivacyInfo manifest pass `plutil` validation.
- [x] Visual QA covers iPhone 16 Pro, iPhone SE, iPad Pro, Dark/Light, Simplified Chinese and XXXL Dynamic Type.
