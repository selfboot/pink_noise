# Drift App Review notes

## Background audio

Drift uses the `audio` background mode only after the user deliberately starts a sound scene. The app generates continuous colored noise and plays bundled offline environmental recordings through `AVAudioSourceNode`; it does not run silent audio, record the microphone, or auto-start after installation. Lock Screen and Control Center expose play/pause through `MPRemoteCommandCenter`.

## Audio content and licensing

White, Pink, Brown, Green, Grey and Blue noise are synthesized locally by app-owned DSP code. Rain, Thunder, Ocean, Wind, Summer Night, Forest Stream, Campfire, Morning Forest, Box Fan, Night Train and Quiet Cabin use eleven bundled CC0 1.0 field recordings with a procedural fallback. Places also add a quiet app-owned scene-identity layer so fan harmonics, train rhythm and aircraft engine beating remain distinguishable on phone speakers. `Audio-Generation-Manifest.json` records the source page, author, license and SHA-256 digest for every file; the build fails if a bundled recording is missing or its digest changes without a manifest update.

## In-app purchase

Drift Pro is one non-consumable, one-time purchase delivered through RevenueCat and Apple's StoreKit. There is no subscription or free-trial countdown. Marked Pro sounds can be previewed for 30 seconds without changing or saving the active mix. The paywall appears when the user tries to add a Pro sound in Studio, add a third layer, change an advanced parameter, use a custom fade, create additional scenes, or run a Shortcut. Restore Purchases is available from both the paywall and Settings.

## Privacy

Drift has no account, advertising, behavioral analytics, microphone access, HealthKit access or cloud sync. Mixes and preferences stay on the device. RevenueCat receives an anonymous app-scoped identifier and purchase history only to deliver and analyze the one-time purchase; it is not linked to the user's identity and is not used for tracking. A user can explicitly export a local diagnostic report or open the Feedback mail composer, which attaches the same report. It contains the app/system version, generic device family, audio route types, playback/recovery state, and up to 200 local technical events. Diagnostics exclude scene names, audio-device names, identifiers, and other user-entered text.

## Regulatory status

Drift is a relaxation and focus sound player. It does not diagnose, prevent,
monitor or treat a disease or physiological condition, does not access health
data and is not a regulated medical device.

## Suggested review path

1. Complete or skip onboarding.
2. Start Pink Noise from Listen.
3. Open Sounds to switch White/Pink/Brown and inspect the offline CC0 Nature recordings.
4. Open Studio to adjust layer volume and save a scene.
5. Set and cancel a Timer.
6. Preview a marked Pro sound in Sounds, then open Studio and choose that sound to inspect the paywall.
7. After unlocking Pro, run “Play a Drift Scene” or “Play a Saved Drift Scene” from Shortcuts.
