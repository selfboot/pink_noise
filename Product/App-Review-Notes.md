# Drift App Review notes

## Background audio

Drift uses the `audio` background mode only after the user deliberately starts a sound scene. The app generates continuous colored noise and plays bundled offline environmental recordings through `AVAudioSourceNode`; it does not run silent audio, record the microphone, or auto-start after installation. Lock Screen and Control Center expose play/pause through `MPRemoteCommandCenter`.

## Audio content and licensing

White, Pink, Brown, Green, Grey and Blue noise are synthesized locally by app-owned DSP code. Rain, Thunder, Ocean, Wind, Box Fan, Night Train and Quiet Cabin use seven bundled CC0 1.0 field recordings with a procedural fallback. Places also add a quiet app-owned scene-identity layer so fan harmonics, train rhythm and aircraft engine beating remain distinguishable on phone speakers. `Audio-Generation-Manifest.json` records the source page, author, license and SHA-256 digest for every file; the build fails if a bundled recording is missing or its digest changes without a manifest update.

## In-app purchase

Drift Pro is one non-consumable, one-time purchase delivered through RevenueCat and Apple's StoreKit. There is no subscription or free-trial countdown. Marked Pro sounds can be previewed for 30 seconds without changing or saving the active mix. The paywall appears when the user tries to add a Pro sound in Studio, add a third layer, change an advanced parameter, use a custom fade, create additional scenes, or run a Shortcut. Restore Purchases is available from both the paywall and Settings.

Before review, replace these placeholders:

- RevenueCat public SDK key and current lifetime Offering.
- App Store Connect non-consumable product.
- Privacy-policy URL and support email.

## Privacy

Drift has no account, advertising, analytics, microphone access, HealthKit access or cloud sync. Mixes and preferences stay on the device. A user can explicitly export up to 200 local technical diagnostic events; diagnostics exclude scene names and other user-entered text.

## Suggested review path

1. Complete or skip onboarding.
2. Start Pink Noise from Listen.
3. Open Sounds to switch White/Pink/Brown and inspect the offline CC0 Nature recordings.
4. Open Studio to adjust layer volume and save a scene.
5. Set and cancel a Timer.
6. Preview a marked Pro sound in Sounds, then open Studio and choose that sound to inspect the paywall.
7. After unlocking Pro, run “Play a Drift Scene” or “Play a Saved Drift Scene” from Shortcuts.
