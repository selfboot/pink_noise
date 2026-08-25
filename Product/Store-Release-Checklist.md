# Drift Store & RevenueCat release checklist

## Required owner configuration

- [ ] Confirm the final bundle identifier (current default: `com.daemonzhao.driftnoise`).
- [ ] Create the App Store Connect app record.
- [ ] Create one non-consumable lifetime product.
- [ ] Create a RevenueCat project connected to that App Store Connect app.
- [ ] Create entitlement `Drift Pro`.
- [ ] Attach the lifetime product to the entitlement and current offering.
- [ ] Set `REVENUECAT_API_KEY` to Drift's public `appl_…` SDK key.
- [x] Replace placeholder privacy and support links with the public repository policy and issue tracker.
- [ ] Select the Apple Development Team and validate signing.
- [ ] Review and paste `Product/App-Store-Metadata.md` and `Product/App-Review-Notes.md` into App Store Connect.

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
- [ ] Wired and Bluetooth route removal pauses when the safety toggle is on.
- [ ] Phone call / Siri interruption resumes only when the system allows it.
- [ ] Timer ends and fades correctly while screen is locked.
- [ ] VoiceOver and Dynamic Type complete the core playback and purchase flows.

## Completed local release gates

- [x] 64 automated tests pass with zero failures and zero skips.
- [x] Release simulator build succeeds.
- [x] Generic iOS Device Release build succeeds for arm64 with code signing disabled.
- [x] Sixty-second fixed-seed Welch/FFT spectral audit passes.
- [x] Release simulator playback profile is within implementation budget: 6.3% CPU, 33 MB physical footprint.
- [x] Audio manifest declares six procedural generators and hash-validates seven CC0 field recordings.
- [x] English and Simplified Chinese localization files and PrivacyInfo manifest pass `plutil` validation.
- [x] Visual QA covers iPhone 16 Pro, iPhone SE, iPad Pro, Dark/Light, Simplified Chinese and XXXL Dynamic Type.
