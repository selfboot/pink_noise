import AVFoundation
import Accelerate
import UIKit
import XCTest
@testable import DriftNoise

final class DriftNoiseTests: XCTestCase {
    func testAudioGraphUsesCanonicalRendererSampleRate() {
        XCTAssertEqual(
            AudioGraphFormatPolicy.sampleRate(sessionSampleRate: 44_100, outputSampleRate: 48_000),
            48_000
        )
        XCTAssertEqual(AudioGraphFormatPolicy.channelCount, 2)
    }

    func testAudioGraphFallsBackWhenRouteFormatIsNotReady() {
        XCTAssertEqual(
            AudioGraphFormatPolicy.sampleRate(sessionSampleRate: 0, outputSampleRate: 44_100),
            48_000
        )
        XCTAssertEqual(
            AudioGraphFormatPolicy.sampleRate(sessionSampleRate: .nan, outputSampleRate: 0),
            48_000
        )
    }

    func testPlaybackSessionUsesOnlyPlaybackCompatibleOptions() {
        let mixed = AudioSessionPolicy.categoryOptions(mixWithOtherAudio: true)
        XCTAssertEqual(mixed, [.mixWithOthers])
        XCTAssertFalse(mixed.contains(.allowAirPlay))
        XCTAssertFalse(mixed.contains(.allowBluetoothA2DP))

        let exclusive = AudioSessionPolicy.categoryOptions(mixWithOtherAudio: false)
        XCTAssertTrue(exclusive.isEmpty)
    }

    func testBluetoothDisconnectContinuesByDefault() {
        XCTAssertFalse(AudioRoutePolicy.pauseOnDisconnectByDefault)
    }

    func testPersonalAudioRouteDetectionCoversHeadphonesAndBluetooth() {
        XCTAssertTrue(AudioRoutePolicy.removedPersonalAudioOutput([.headphones]))
        XCTAssertTrue(AudioRoutePolicy.removedPersonalAudioOutput([.bluetoothA2DP]))
        XCTAssertTrue(AudioRoutePolicy.removedPersonalAudioOutput([.bluetoothHFP]))
        XCTAssertTrue(AudioRoutePolicy.removedPersonalAudioOutput([.bluetoothLE]))
        XCTAssertTrue(AudioRoutePolicy.removedPersonalAudioOutput([.usbAudio]))
        XCTAssertFalse(AudioRoutePolicy.removedPersonalAudioOutput([.builtInSpeaker]))
        XCTAssertFalse(AudioRoutePolicy.removedPersonalAudioOutput([]))
    }

    func testFeedbackMailPayloadIncludesDraftSystemInfoAndSelectedScreenshots() {
        let screenshot = FeedbackAttachment(data: Data([1, 2, 3]), mimeType: "image/jpeg", fileName: "screen.jpg")
        let payload = FeedbackMailPayload.make(
            kind: .bug, title: "  Playback pauses \n", details: "  After changing the output.  ",
            systemInfo: FeedbackSystemInfo(appVersion: "1.2.0 (44)", device: "iPhone", systemVersion: "26.3", locale: "zh_CN"),
            attachments: [screenshot]
        )
        XCTAssertEqual(payload.recipients, ["xuezaigds@gmail.com"])
        XCTAssertEqual(payload.subject, "[Bug] Pink Noise · Playback pauses")
        XCTAssertTrue(payload.body.contains("After changing the output."))
        XCTAssertTrue(payload.body.contains("1.2.0 (44)"))
        XCTAssertEqual(payload.attachments.count, 1)
        XCTAssertEqual(payload.attachments.first?.data, screenshot.data)
        XCTAssertEqual(payload.attachments.first?.mimeType, "image/jpeg")
        XCTAssertFalse(payload.attachments.contains { $0.fileName.contains("Diagnostics") })
    }

    func testFeedbackEmailFallbackPreservesReservedCharactersAndDoesNotAddRecipients() throws {
        let payload = FeedbackMailPayload.make(
            kind: .feature, title: "雨声 & 风声 + #1?", details: "Line 1\n&cc=other@example.com\n100% calm + soft",
            systemInfo: FeedbackSystemInfo(appVersion: "1.2.0", device: "iPad", systemVersion: "26.3", locale: "en_US")
        )
        let components = try XCTUnwrap(URLComponents(url: XCTUnwrap(payload.mailtoURL), resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, "xuezaigds@gmail.com")
        XCTAssertEqual(components.queryItems?.map(\.name), ["subject", "body"])
        XCTAssertEqual(components.queryItems?.first?.value, payload.subject)
        XCTAssertEqual(components.queryItems?.last?.value, payload.body)
        XCTAssertTrue(payload.copyText.contains(payload.subject))
        XCTAssertTrue(payload.copyText.contains(payload.body))
    }

    func testManualAppReviewLinkTargetsDriftNoiseWriteReview() {
        let url = URLComponents(url: DriftAppLinks.review, resolvingAgainstBaseURL: false)
        XCTAssertEqual(url?.host, "apps.apple.com")
        XCTAssertEqual(url?.path, "/app/id6804721972")
        XCTAssertEqual(url?.queryItems, [URLQueryItem(name: "action", value: "write-review")])
    }

    func testNowPlayingMigrationDisablesMixingExactlyOnce() {
        XCTAssertFalse(AudioSessionPolicy.resolvedMixPreference(
            storedValue: true,
            didApplyNowPlayingMigration: false
        ))
        XCTAssertFalse(AudioSessionPolicy.resolvedMixPreference(
            storedValue: nil,
            didApplyNowPlayingMigration: false
        ))

        XCTAssertTrue(AudioSessionPolicy.resolvedMixPreference(
            storedValue: true,
            didApplyNowPlayingMigration: true
        ))
        XCTAssertFalse(AudioSessionPolicy.resolvedMixPreference(
            storedValue: false,
            didApplyNowPlayingMigration: true
        ))
        XCTAssertFalse(AudioSessionPolicy.resolvedMixPreference(
            storedValue: nil,
            didApplyNowPlayingMigration: true
        ))
    }

    func testFreeAndProNoiseCatalog() {
        XCTAssertEqual(NoiseKind.allCases.count, 6)
        XCTAssertEqual(NoiseKind.allCases.filter(\.isPro), [.green, .grey, .blue])
        XCTAssertEqual(NoiseKind.allCases.filter { !$0.isPro }, [.white, .pink, .brown])
    }

    func testAmbientCatalogCoversNatureAndPlaces() {
        XCTAssertEqual(AmbientKind.allCases.filter { $0.group == .nature }.count, 8)
        XCTAssertEqual(AmbientKind.allCases.filter { $0.group == .places }.count, 6)
        XCTAssertEqual(AmbientKind.allCases.filter { !$0.isPro }, [.rain])
        XCTAssertEqual(
            AmbientKind.libraryKinds(in: .nature),
            [.rain, .ocean, .thunder, .campfire, .forestStream, .summerNight, .forestMorning, .wind]
        )
        XCTAssertEqual(
            AmbientKind.libraryKinds(in: .places),
            [.airConditioner, .quietCafe, .warmLaundry, .fan, .train, .cabin]
        )
    }

    func testEveryAmbientSceneHasBundledAudio() {
        let names = AmbientKind.allCases.map(\.audioAssetName)
        XCTAssertEqual(Set(names).count, AmbientKind.allCases.count)
        for name in names {
            let url = Bundle.main.url(forResource: name, withExtension: "m4a", subdirectory: "AudioSamples")
                ?? Bundle.main.url(forResource: name, withExtension: "m4a")
            XCTAssertNotNil(url, "Missing ambient recording: \(name)")
        }
    }

    func testAmbientRecordingsAreLongEnoughToAvoidShortObviousLoops() throws {
        for kind in AmbientKind.allCases {
            let url = try XCTUnwrap(
                Bundle.main.url(forResource: kind.audioAssetName, withExtension: "m4a", subdirectory: "AudioSamples")
                    ?? Bundle.main.url(forResource: kind.audioAssetName, withExtension: "m4a")
            )
            let file = try AVAudioFile(forReading: url)
            let duration = Double(file.length) / file.processingFormat.sampleRate
            let minimumDuration = kind.group == .places ? 120.0 : 55.0
            XCTAssertGreaterThanOrEqual(
                duration,
                minimumDuration,
                "\(kind.rawValue) is only \(duration)s"
            )
        }
    }

    func testEveryAmbientSceneHasPhotographicArtwork() {
        let names = AmbientKind.allCases.map(\.sceneAssetName)
        XCTAssertEqual(Set(names).count, AmbientKind.allCases.count)
        for name in names {
            XCTAssertNotNil(UIImage(named: name), "Missing ambient photograph: \(name)")
        }
    }

    func testSoundLayerRoundTrip() throws {
        let layers = [
            SoundLayer(source: .noise(.pink), volume: 0.67, tone: 0.4, warmth: 0.7, width: 0.3),
            SoundLayer(source: .ambient(.rain), volume: 0.22, tone: 0.5, warmth: 0.4, width: 0.8)
        ]
        let data = try JSONEncoder().encode(layers)
        let decoded = try JSONDecoder().decode([SoundLayer].self, from: data)
        XCTAssertEqual(decoded, layers)
    }

    func testSoundSceneSafetyRepairsDuplicateIDsAndInvalidValues() {
        let repeatedID = UUID()
        let normalized = SoundSceneSafety.normalizedLayers([
            SoundLayer(
                id: repeatedID,
                source: .ambient(.rain),
                volume: .nan,
                tone: -.infinity,
                warmth: 3,
                width: -2
            ),
            SoundLayer(id: repeatedID, source: .ambient(.rain), volume: 0.4)
        ])

        XCTAssertEqual(normalized.count, 2)
        XCTAssertEqual(Set(normalized.map(\.id)).count, 2)
        XCTAssertTrue(normalized.allSatisfy { layer in
            layer.volume.isFinite && (0...1).contains(layer.volume)
                && layer.tone.isFinite && (0...1).contains(layer.tone)
                && layer.warmth.isFinite && (0...1).contains(layer.warmth)
                && layer.width.isFinite && (0...1).contains(layer.width)
        })
        XCTAssertEqual(SoundSceneSafety.normalizedMasterVolume(.nan), 0.78)
        XCTAssertEqual(SoundSceneSafety.normalizedMasterVolume(4), 1)
    }

    func testRendererAcceptsRepeatedAmbientSourcesAndLayerIDs() {
        let renderer = NoiseRenderer()
        let repeatedLayer = SoundLayer(
            id: UUID(),
            source: .ambient(.rain),
            volume: 0.3
        )

        renderer.update(layers: [repeatedLayer, repeatedLayer], masterGain: 0.78)
        renderer.update(layers: [repeatedLayer, repeatedLayer], masterGain: 0.62)
        renderer.update(layers: [repeatedLayer, repeatedLayer], masterGain: .nan)
    }

    @MainActor
    func testAudioControllerRejectsNonfiniteRuntimeGain() {
        let audio = AudioEngineController()
        audio.setRuntimeGain(.nan)
        XCTAssertEqual(audio.currentRuntimeGain, 1)
    }

    func testCorruptScenePayloadFallsBackToAnEmptyRepairableScene() {
        let scene = SceneRecord(name: "Corrupt", layers: ListeningPreset.deepRest.layers)
        scene.layersData = Data([0xFF, 0x00, 0x7F])

        XCTAssertTrue(scene.layers.isEmpty)
        XCTAssertTrue(SoundSceneSafety.normalizedLayers(scene.layers).isEmpty)
    }

    func testSceneRecordPersistsLayerPayload() {
        let layers = ListeningPreset.deepRest.layers
        let scene = SceneRecord(name: "Deep Rest", layers: layers)
        XCTAssertEqual(scene.name, "Deep Rest")
        XCTAssertEqual(scene.layers, layers)
        XCTAssertEqual(scene.snapshot.layers, layers)
        XCTAssertEqual(scene.schemaVersion, 1)
        XCTAssertEqual(scene.snapshot.masterVolume, 0.78, accuracy: 0.0001)
    }

    func testSceneRecordReadsLegacyLayerArrayPayload() throws {
        let layers = ListeningPreset.softFocus.layers
        let scene = SceneRecord(name: "Legacy", layers: [])
        scene.layersData = try JSONEncoder().encode(layers)
        XCTAssertEqual(scene.layers, layers)
    }

    func testFreePresetsDoNotUseAnyLockedSource() {
        for preset in ListeningPreset.allCases {
            XCTAssertFalse(preset.isPro, "\(preset.name) unexpectedly uses a Pro source")
            XCTAssertTrue(
                preset.layers.allSatisfy { !$0.source.isPro },
                "\(preset.name) unexpectedly uses a Pro source"
            )
        }
    }

    func testLegacyLayerWithoutMuteFlagDefaultsToAudible() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000010","source":{"noise":{"_0":"pink"}},"volume":0.7,"tone":0.5,"warmth":0.5,"width":0.5}"#
        let layer = try JSONDecoder().decode(SoundLayer.self, from: Data(json.utf8))
        XCTAssertEqual(layer.source, .noise(.pink))
        XCTAssertFalse(layer.isMuted)
    }

    func testUnknownSourceIsPreservedAsRepairablePlaceholder() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000011","source":{"kind":"ambient","id":"future-stream"},"volume":0.7,"tone":0.5,"warmth":0.5,"width":0.5,"isMuted":false}"#
        let layer = try JSONDecoder().decode(SoundLayer.self, from: Data(json.utf8))
        XCTAssertEqual(layer.source, .unavailable("ambient.future-stream"))
        XCTAssertTrue(layer.source.isUnavailable)

        let roundTrip = try JSONDecoder().decode(
            SoundLayer.self,
            from: JSONEncoder().encode(layer)
        )
        XCTAssertEqual(roundTrip.source, layer.source)
    }

    func testAppearanceMapping() {
        XCTAssertNil(AppAppearance.system.colorScheme)
        XCTAssertNotNil(AppAppearance.light.colorScheme)
        XCTAssertNotNil(AppAppearance.dark.colorScheme)
    }

    func testRevenueCatConfigurationRejectsPlaceholders() {
        XCTAssertFalse(PurchaseManager.isValidPublicSDKKey(""))
        XCTAssertFalse(PurchaseManager.isValidPublicSDKKey("YOUR_REVENUECAT_PUBLIC_SDK_KEY"))
        XCTAssertFalse(PurchaseManager.isValidPublicSDKKey("appl_your_placeholder"))
        XCTAssertTrue(PurchaseManager.isValidPublicSDKKey("appl_1234567890abcdef"))
    }

    func testRevenueCatOfferingOnlyAcceptsLifetimeProducts() {
        XCTAssertTrue(PurchaseManager.isLifetimePackage(
            packageIdentifier: "$rc_lifetime",
            productIdentifier: "com.example.drift.pro"
        ))
        XCTAssertTrue(PurchaseManager.isLifetimePackage(
            packageIdentifier: "default",
            productIdentifier: "com.example.drift.forever"
        ))
        XCTAssertFalse(PurchaseManager.isLifetimePackage(
            packageIdentifier: "$rc_annual",
            productIdentifier: "com.example.drift.pro.yearly"
        ))
    }

    @MainActor
    func testDiagnosticEventsPersistAcrossRelaunchAndRemainBounded() throws {
        let suiteName = "DriftNoiseTests.Diagnostics.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = DiagnosticLog(defaults: defaults)
        first.record("audio.test_initial")
        XCTAssertEqual(first.eventCount, 1)

        let restored = DiagnosticLog(defaults: defaults)
        XCTAssertEqual(restored.eventCount, 1)
        XCTAssertTrue(restored.exportText.contains("audio.test_initial"))
        let detailed = restored.exportText(contextLines: [
            "pause_when_headphones_disconnect=false",
            "current_outputs=Speaker"
        ])
        XCTAssertTrue(detailed.contains("[Environment]"))
        XCTAssertTrue(detailed.contains("[Audio state]"))
        XCTAssertTrue(detailed.contains("pause_when_headphones_disconnect=false"))
        XCTAssertTrue(detailed.contains("[Recent events: 1/200]"))

        for index in 0..<205 {
            restored.record("audio.test_sequence index=\(index)")
        }
        let bounded = DiagnosticLog(defaults: defaults)
        XCTAssertEqual(bounded.eventCount, 200)
        XCTAssertFalse(bounded.exportText.contains("audio.test_initial"))
        XCTAssertFalse(bounded.exportText.contains("audio.test_sequence index=0\n"))
        XCTAssertTrue(bounded.exportText.contains("audio.test_sequence index=204"))
    }

    @MainActor
    func testUnconfiguredRevenueCatResolvesToSafeFreeState() {
        let purchases = PurchaseManager()
        purchases.configure(
            apiKey: "YOUR_REVENUECAT_PUBLIC_SDK_KEY",
            entitlementID: "drift_pro"
        )
        XCTAssertFalse(purchases.isConfigured)
        XCTAssertFalse(purchases.isPro)
        XCTAssertEqual(purchases.entitlementResolution, .resolved)
    }

    func testAppLocalizationFollowsInAppLanguageSelection() {
        let key = "drift.language"
        let previous = UserDefaults.standard.object(forKey: key)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        let translations: [(AppLanguage, String, String)] = [
            (.english, "Soft Rain", "Restore Purchases"),
            (.french, "Pluie légère", "Restaurer les achats"),
            (.german, "Sanfter Regen", "Käufe wiederherstellen"),
            (.spanish, "Lluvia suave", "Restaurar compras"),
            (.japanese, "やさしい雨", "購入を復元"),
            (.korean, "잔잔한 빗소리", "구매 내역 복원"),
            (.traditionalChinese, "綿綿細雨", "回復購買項目"),
            (.simplifiedChinese, "轻柔雨声", "恢复购买")
        ]
        for (language, rain, restore) in translations {
            UserDefaults.standard.set(language.rawValue, forKey: key)
            XCTAssertEqual(AppLocalization.language, language)
            XCTAssertEqual(AmbientKind.rain.name, rain)
            XCTAssertEqual(AppLocalization.string("Restore purchases"), restore)
        }

        UserDefaults.standard.set("unsupported", forKey: key)
        XCTAssertEqual(AppLocalization.language, .system)
        XCTAssertEqual(AmbientKind.rain.name, Bundle.main.localizedString(forKey: "Soft Rain", value: nil, table: nil))
    }

    func testSelectingTheSystemLanguageAgainKeepsRegionalTimeFormatting() {
        let time = Date(timeIntervalSinceReferenceDate: 61_200)
        let style = Date.FormatStyle(date: .omitted, time: .shortened)
        let cases: [(AppLanguage, String)] = [(.spanish, "es_MX"), (.english, "en_GB")]
        for (language, identifier) in cases {
            let system = Locale(identifier: identifier)
            let selected = language.locale(preserving: system)
            XCTAssertEqual(AppLanguage.system.locale(preserving: system), system)
            XCTAssertEqual(selected.region, system.region)
            XCTAssertEqual(selected.hourCycle, system.hourCycle)
            XCTAssertEqual(time.formatted(style.locale(selected)), time.formatted(style.locale(system)))
        }
    }

    func testLanguageSwitchHonorsCustomHourCycleAndChineseScript() {
        for identifier in ["en_US@hours=h23", "en_GB@hours=h12"] {
            let system = Locale(identifier: identifier)
            let french = AppLanguage.french.locale(preserving: system)
            XCTAssertEqual(french.language.languageCode?.identifier, "fr")
            XCTAssertEqual(french.region, system.region)
            XCTAssertEqual(french.hourCycle, system.hourCycle)
        }

        let simplified = AppLanguage.simplifiedChinese.locale(preserving: Locale(identifier: "zh_TW"))
        let traditional = AppLanguage.traditionalChinese.locale(preserving: Locale(identifier: "zh_CN"))
        XCTAssertEqual(simplified.language.script?.identifier, "Hans")
        XCTAssertEqual(traditional.language.script?.identifier, "Hant")
    }

    func testEveryLanguageHasMatchingBundledResources() throws {
        let locales = AppLanguage.allCases.compactMap(\.bundleLocalization)
        XCTAssertEqual(Set(Bundle.main.localizations).subtracting(["Base"]), Set(locales))
        XCTAssertEqual(Set(AppLanguage.allCases.map(\.menuTitle)).count, AppLanguage.allCases.count)

        // Read each file directly so Bundle's English fallback cannot mask a missing table.
        for table in ["Localizable", "InfoPlist", "AppShortcuts"] {
            func keys(_ language: String) throws -> Set<String> {
                let url = Bundle.main.bundleURL.appendingPathComponent("\(language).lproj/\(table).strings")
                let entries = try PropertyListDecoder().decode([String: String].self, from: Data(contentsOf: url))
                return Set(entries.keys)
            }
            let reference = try keys("en")
            XCTAssertFalse(reference.isEmpty)
            if table == "Localizable" { XCTAssertGreaterThanOrEqual(reference.count, 250) }
            for locale in locales {
                XCTAssertEqual(try keys(locale), reference, "\(locale)/\(table)")
            }
        }
    }

    @MainActor
    func testLockedSoundRecordsTheActionBeforeShowingPaywall() {
        let model = AppModel()
        model.selectNoise(.green, isPro: false)
        XCTAssertEqual(model.pendingPremiumAction, .selectNoise(.green))
        XCTAssertTrue(model.showPaywall)

        model.showPaywall = false
        model.selectAmbient(.fan, isPro: false)
        XCTAssertEqual(model.pendingPremiumAction, .selectAmbient(.fan))
        XCTAssertTrue(model.showPaywall)
    }

    @MainActor
    func testSelectingAmbientReplacesRainAndUsesSceneCalibration() {
        let model = AppModel()
        model.selectAmbient(.thunder, isPro: true)
        defer { model.audio.stop() }

        let ambientLayers = model.layers.filter {
            if case .ambient = $0.source { return true }
            return false
        }
        XCTAssertEqual(ambientLayers.count, 1)
        XCTAssertEqual(ambientLayers.first?.source, .ambient(.thunder))
        XCTAssertEqual(ambientLayers.first?.volume, AmbientKind.thunder.mixVolume)
        XCTAssertEqual(ambientLayers.first?.tone, AmbientKind.thunder.defaultTone)
        XCTAssertEqual(ambientLayers.first?.warmth, AmbientKind.thunder.defaultWarmth)
        XCTAssertEqual(model.activeAmbient, .thunder)
        XCTAssertEqual(model.visualAmbient, .thunder)
    }

    @MainActor
    func testSelectingNoiseAppliesItsOwnAudibleCalibration() {
        let model = AppModel()
        defer { model.audio.stop() }

        for kind in NoiseKind.allCases {
            model.selectNoise(kind, isPro: true)
            let layer = model.layers.first {
                if case .noise = $0.source { return true }
                return false
            }
            XCTAssertEqual(layer?.source, .noise(kind))
            XCTAssertEqual(layer?.volume, kind.mixVolume)
            XCTAssertEqual(layer?.tone, kind.defaultTone)
            XCTAssertEqual(layer?.warmth, kind.defaultWarmth)
            XCTAssertEqual(layer?.width, kind.defaultWidth)
        }
    }

    @MainActor
    func testSoundsLibrarySelectionReplacesTheWholeMix() {
        let model = AppModel()
        defer { model.audio.stop() }

        model.selectLibrarySource(.noise(.grey), isPro: true)
        XCTAssertEqual(model.layers.count, 1)
        XCTAssertEqual(model.activeLibrarySource, .noise(.grey))

        model.selectLibrarySource(.ambient(.thunder), isPro: true)
        XCTAssertEqual(model.layers.count, 1)
        XCTAssertEqual(model.layers.first?.source, .ambient(.thunder))
        XCTAssertEqual(model.activeLibrarySource, .ambient(.thunder))
        XCTAssertFalse(model.layers.contains { $0.source == .noise(.grey) })
    }

    @MainActor
    func testLockedPreviewDrivesItsOwnSceneEffect() {
        let model = AppModel()
        model.selectAmbient(.rain, isPro: true)
        XCTAssertEqual(model.activeAmbient, .rain)
        model.previewLockedSource(.ambient(.thunder), durationSeconds: 2)
        defer {
            model.stopPreview()
            model.audio.stop()
        }
        XCTAssertEqual(model.activeAmbient, .rain)
        XCTAssertEqual(model.visualAmbient, .thunder)
    }

    func testEveryProceduralSourceRendersFiniteAudio() {
        let sources = NoiseKind.allCases.map { SoundSource.noise($0) }
            + AmbientKind.allCases.map { SoundSource.ambient($0) }

        for source in sources {
            let samples = render(source: source, frameCount: 8_192)
            XCTAssertTrue(samples.allSatisfy(\.isFinite), "\(source.title) produced NaN or Inf")
            XCTAssertGreaterThan(rms(samples), 0.0001, "\(source.title) was silent")
            XCTAssertLessThanOrEqual(samples.map(abs).max() ?? 0, 1, "\(source.title) clipped")
            XCTAssertLessThan(abs(mean(samples)), 0.06, "\(source.title) has excessive DC offset")
        }
    }

    func testAmbientSourcesHaveComparableRMS() {
        let levels = Dictionary(uniqueKeysWithValues: AmbientKind.allCases.map { kind in
            let samples = render(source: .ambient(kind), frameCount: 48_000 * 12)
            return (kind, rms(samples))
        })
        let quietest = levels.values.min() ?? 0
        let loudest = levels.values.max() ?? 0
        XCTContext.runActivity(named: "Ambient RMS \(levels)") { _ in }
        XCTAssertGreaterThan(quietest, 0.015, "Ambient levels: \(levels)")
        // Raw field recordings retain scene dynamics; user-facing calibration
        // is validated separately below.
        XCTAssertLessThan(loudest / max(quietest, 0.000_001), 5, "Ambient levels: \(levels)")
    }

    func testCalibratedAmbientScenesStartAudibly() {
        var limitedRatios: [AmbientKind: Float] = [:]
        let levels = Dictionary(uniqueKeysWithValues: AmbientKind.allCases.map { kind in
            let renderer = NoiseRenderer(ambientSessionSalt: 0)
            let layer = SoundLayer(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000021")!,
                source: .ambient(kind),
                volume: kind.mixVolume,
                tone: kind.defaultTone,
                warmth: kind.defaultWarmth,
                width: 0.74
            )
            renderer.prepareAmbientSamples(for: [layer])
            renderer.update(layers: [layer], masterGain: 1)
            let samples = render(renderer: renderer, frameCount: 48_000 * 2)
            limitedRatios[kind] = Float(samples.lazy.filter { abs($0) >= 0.82 }.count)
                / Float(max(samples.count, 1))
            return (kind, rms(samples))
        })
        let quietest = levels.values.min() ?? 0
        let loudest = levels.values.max() ?? 0
        let noiseLevels = NoiseKind.allCases.map {
            rms(renderCalibratedNoise($0, frameCount: 48_000 * 2))
        }.sorted()
        let medianNoise = noiseLevels[noiseLevels.count / 2]
        XCTContext.runActivity(named: "Calibrated ambient RMS \(levels); noise RMS \(noiseLevels)") { _ in }
        XCTContext.runActivity(named: "Ambient safety-knee occupation \(limitedRatios)") { _ in }
        XCTAssertGreaterThan(quietest, 0.008, "Calibrated ambient levels: \(levels)")
        XCTAssertLessThan(loudest / max(quietest, 0.000_001), 1.4, "Calibrated ambient levels: \(levels)")
        XCTAssertGreaterThan(levels[.thunder] ?? 0, 0.02, "Thunder must be audible immediately: \(levels)")
        XCTAssertGreaterThanOrEqual(
            quietest,
            medianNoise * 0.64,
            "Even the quietest default ambient scene must remain clearly audible beside noise colours: ambient=\(levels), noise=\(noiseLevels)"
        )
        XCTAssertLessThanOrEqual(
            loudest,
            medianNoise * 1.8,
            "Ambient calibration must not solve quiet playback by becoming harsh: ambient=\(levels), noise=\(noiseLevels)"
        )
        XCTAssertLessThan(
            limitedRatios.values.max() ?? 1,
            0.03,
            "No scene may spend a perceptible amount of time in the safety limiter: \(limitedRatios)"
        )
    }

    func testPlaceScenesHaveDistinctSpectralAndTemporalFingerprints() {
        let places = AmbientKind.libraryKinds(in: .places)
        var roughnessValues: [AmbientKind: Float] = [:]
        let profiles = Dictionary(uniqueKeysWithValues: places.map { kind in
            let renderer = NoiseRenderer(ambientSessionSalt: 0)
            let layer = SoundLayer(
                    id: UUID(uuidString: "00000000-0000-0000-0000-000000000041")!,
                    source: .ambient(kind),
                    volume: kind.mixVolume,
                    tone: kind.defaultTone,
                    warmth: kind.defaultWarmth,
                    width: 0.74
            )
            renderer.prepareAmbientSamples(for: [layer])
            renderer.update(layers: [layer], masterGain: 1)
            let samples = render(renderer: renderer, frameCount: 48_000 * 8)
            roughnessValues[kind] = roughness(samples)
            return (kind, spectralBandProfile(samples))
        })

        XCTContext.runActivity(named: "Places spectral profiles \(profiles)") { _ in }
        XCTContext.runActivity(named: "Places temporal roughness \(roughnessValues)") { _ in }
        let temporalValues = Array(roughnessValues.values)
        XCTAssertTrue(temporalValues.allSatisfy(\.isFinite))
        XCTAssertGreaterThan(
            temporalValues.max() ?? 0,
            (temporalValues.min() ?? 0) * 1.05,
            "Place recordings must not all have the same temporal texture: \(roughnessValues)"
        )
        for (index, first) in places.enumerated() {
            for second in places.dropFirst(index + 1) {
                let spectralDistance = sqrt(zip(profiles[first]!, profiles[second]!).reduce(Float.zero) {
                    $0 + pow($1.0 - $1.1, 2)
                })
                XCTAssertGreaterThan(
                    spectralDistance,
                    1,
                    "\(first.rawValue) and \(second.rawValue) had the same tonal balance: \(profiles)"
                )
            }
        }
    }

    func testPlaceScenesExposeRecognizableSemanticCues() {
        let samples = Dictionary(uniqueKeysWithValues: [AmbientKind.fan, .train, .cabin].map { kind in
            let renderer = NoiseRenderer(ambientSessionSalt: 0)
            let layer = SoundLayer(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000042")!,
                source: .ambient(kind),
                volume: kind.mixVolume,
                tone: kind.defaultTone,
                warmth: kind.defaultWarmth,
                width: 0.74
            )
            renderer.prepareAmbientSamples(for: [layer])
            renderer.update(layers: [layer], masterGain: 1)
            return (kind, render(renderer: renderer, frameCount: 48_000 * 12))
        })

        let fanHarmonics = samples.mapValues {
            harmonicProminence($0, frequencies: [114.8, 172.2, 229.6])
        }
        let trainRhythm = samples.mapValues {
            envelopePulseProminence($0, frequency: 1.65)
        }
        let cabinEngine = samples.mapValues {
            harmonicProminence($0, frequencies: [91.2, 94.1, 182.4, 188.2])
        }

        XCTContext.runActivity(named: "Fan harmonics \(fanHarmonics)") { _ in }
        XCTContext.runActivity(named: "Train rail rhythm \(trainRhythm)") { _ in }
        XCTContext.runActivity(named: "Cabin engine pair \(cabinEngine)") { _ in }

        XCTAssertGreaterThan(
            fanHarmonics[.fan] ?? -.infinity,
            max(fanHarmonics[.train] ?? 0, fanHarmonics[.cabin] ?? 0) + 0.5,
            "The fan needs audible blade/motor harmonics: \(fanHarmonics)"
        )
        XCTAssertGreaterThan(
            trainRhythm[.train] ?? -.infinity,
            max(trainRhythm[.fan] ?? 0, trainRhythm[.cabin] ?? 0) + 0.5,
            "The train needs an audible rail-joint rhythm: \(trainRhythm)"
        )
        // Rail joints should be audible as low thuds. Look for recurring
        // sharp clicks in 5 ms windows, ignoring isolated carriage sounds.
        let train = samples[.train]!
        let differences = zip(train.dropFirst(), train).map { $0 - $1 }
        let blocks = stride(from: 0, through: differences.count - 240, by: 240).map { start in
            rms(Array(differences[start..<(start + 240)]))
        }.sorted()
        XCTAssertLessThan(blocks[blocks.count * 99 / 100], blocks[blocks.count / 2] * 5)
        XCTAssertGreaterThan(
            cabinEngine[.cabin] ?? -.infinity,
            max(cabinEngine[.fan] ?? 0, cabinEngine[.train] ?? 0) + 0.5,
            "The cabin needs its close engine-frequency pair: \(cabinEngine)"
        )
    }

    func testSixtySecondWelchSpectralOrdering() {
        var slopes: [NoiseKind: Float] = [:]
        for kind in NoiseKind.allCases {
            let samples = render(source: .noise(kind), frameCount: 48_000 * 60)
            slopes[kind] = welchSlope(samples)
            XCTAssertTrue(slopes[kind]?.isFinite == true)
        }

        let brown = slopes[.brown]!
        let pink = slopes[.pink]!
        let white = slopes[.white]!
        let blue = slopes[.blue]!
        XCTAssertLessThan(brown, pink, "Brown \(brown), Pink \(pink)")
        XCTAssertLessThan(pink, white, "Pink \(pink), White \(white)")
        XCTAssertLessThan(white, blue, "White \(white), Blue \(blue)")
        // 100 Hz to 10 kHz, dB per octave, per the noise color specification.
        XCTAssertEqual(white, 0, accuracy: 1)
        XCTAssertEqual(pink, -3, accuracy: 0.75)
        XCTAssertEqual(brown, -6, accuracy: 1)
        XCTAssertEqual(blue, 3, accuracy: 1)
    }

    func testAllSixNoiseColorsHaveDistinctCalibratedSpectralFingerprints() {
        let profiles = Dictionary(uniqueKeysWithValues: NoiseKind.allCases.map { kind in
            (kind, spectralBandProfile(renderCalibratedNoise(kind, frameCount: 48_000 * 8)))
        })

        for (index, first) in NoiseKind.allCases.enumerated() {
            for second in NoiseKind.allCases.dropFirst(index + 1) {
                let lhs = profiles[first]!
                let rhs = profiles[second]!
                let distance = sqrt(zip(lhs, rhs).reduce(Float.zero) { result, pair in
                    result + pow(pair.0 - pair.1, 2)
                })
                XCTAssertGreaterThan(
                    distance,
                    1.5,
                    "\(first.rawValue) and \(second.rawValue) were too similar: \(lhs), \(rhs)"
                )
            }
        }

        let brown = profiles[.brown]!
        let pink = profiles[.pink]!
        let white = profiles[.white]!
        let green = profiles[.green]!
        let grey = profiles[.grey]!
        let blue = profiles[.blue]!
        XCTAssertGreaterThan(brown[0] - brown[2], 16)
        XCTAssertGreaterThan(pink[0] - pink[2], 6)
        XCTAssertLessThan(abs(white[0] - white[2]), 12)
        XCTAssertGreaterThan(green[1] - green[2], 12)
        XCTAssertGreaterThan(blue[2] - blue[0], 8)
        XCTAssertGreaterThan(grey[2] - brown[2], 8)
    }

    func testRendererSurvivesRapidTopologyAndSourceChanges() {
        let renderer = NoiseRenderer()
        let sources = NoiseKind.allCases.map(SoundSource.noise)
            + AmbientKind.allCases.map(SoundSource.ambient)
        // Exercise several minutes worth of render callbacks while the mix is
        // repeatedly rebuilt, which catches leaked retiring layers and
        // non-finite filter state without making CI wait in real time.
        for iteration in 0..<500 {
            let count = iteration % 3 + 1
            var layers: [SoundLayer] = []
            for offset in 0..<count {
                let identifier = String(
                    format: "00000000-0000-0000-0000-%012d",
                    offset + 30
                )
                let sourceIndex = (iteration + offset) % sources.count
                let layer = SoundLayer(
                    id: UUID(uuidString: identifier)!,
                    source: sources[sourceIndex],
                    volume: 0.2 + Double(offset) * 0.2,
                    tone: Double(iteration % 11) / 10.0,
                    warmth: Double((iteration + 3) % 11) / 10.0,
                    width: Double((iteration + 7) % 11) / 10.0,
                    isMuted: iteration % 9 == 0 && offset == 0
                )
                layers.append(layer)
            }
            renderer.update(layers: layers, masterGain: 0.8)
            let samples = render(renderer: renderer, frameCount: 1_024)
            XCTAssertTrue(samples.allSatisfy(\.isFinite))
        }
        XCTAssertEqual(renderer.renderAnomalyCount, 0)
    }

    func testNoiseColorsHaveExpectedRelativeHighFrequencyEnergy() {
        let brown = roughness(render(source: .noise(.brown), frameCount: 32_768))
        let pink = roughness(render(source: .noise(.pink), frameCount: 32_768))
        let white = roughness(render(source: .noise(.white), frameCount: 32_768))
        let blue = roughness(render(source: .noise(.blue), frameCount: 32_768))

        XCTAssertLessThan(brown, pink)
        XCTAssertLessThan(pink, white)
        XCTAssertLessThan(white, blue)
    }

    func testProceduralRendererIsDeterministicForAFixedLayerID() {
        XCTAssertEqual(
            render(source: .noise(.pink), frameCount: 4_096),
            render(source: .noise(.pink), frameCount: 4_096)
        )
    }

    func testLayerGainChangeRampsInsteadOfJumpingToSilence() {
        let renderer = NoiseRenderer()
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let audible = SoundLayer(id: id, source: .noise(.pink), volume: 1, tone: 0.5, warmth: 0, width: 0)
        renderer.update(layers: [audible], masterGain: 1)
        _ = render(renderer: renderer, frameCount: 8_192)

        var silentTarget = audible
        silentTarget.volume = 0
        renderer.update(layers: [silentTarget], masterGain: 1)
        let ramp = render(renderer: renderer, frameCount: 24_000)

        XCTAssertGreaterThan(rms(Array(ramp.prefix(1_000))), rms(Array(ramp.suffix(1_000))) * 5)
        XCTAssertGreaterThan(rms(Array(ramp.prefix(100))), 0.001)
    }

    func testMutedLayerRampsToSilence() {
        let renderer = NoiseRenderer()
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000012")!
        var layer = SoundLayer(id: id, source: .noise(.white), volume: 0.8)
        renderer.update(layers: [layer], masterGain: 1)
        _ = render(renderer: renderer, frameCount: 8_192)

        layer.isMuted = true
        renderer.update(layers: [layer], masterGain: 1)
        let faded = render(renderer: renderer, frameCount: 32_768)
        XCTAssertGreaterThan(rms(Array(faded.prefix(1_000))), 0.001)
        XCTAssertLessThan(rms(Array(faded.suffix(1_000))), 0.000_1)
    }

    func testMutedLayerDoesNotAttenuateTheAudibleMix() {
        let audible = SoundLayer(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000081")!,
            source: .noise(.pink),
            volume: 0.68,
            tone: 0.52,
            warmth: 0.34,
            width: 0.5
        )
        var muted = SoundLayer(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000082")!,
            source: .ambient(.rain),
            volume: 0.9
        )
        muted.isMuted = true

        let soloRenderer = NoiseRenderer()
        soloRenderer.update(layers: [audible], masterGain: 1)
        let solo = render(renderer: soloRenderer, frameCount: 48_000)

        let mixedRenderer = NoiseRenderer()
        mixedRenderer.update(layers: [audible, muted], masterGain: 1)
        let withMutedLayer = render(renderer: mixedRenderer, frameCount: 48_000)

        XCTAssertEqual(rms(solo), rms(withMutedLayer), accuracy: 0.001)
    }

    func testSourceReplacementCrossfadesAndRetiresTheOldRuntime() {
        let renderer = NoiseRenderer()
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000083")!
        let brown = SoundLayer(id: id, source: .noise(.brown), volume: 0.7)
        renderer.update(layers: [brown], masterGain: 1)
        let before = render(renderer: renderer, frameCount: 8_192)
        XCTAssertEqual(renderer.runtimeCountForTesting, 1)

        let blue = SoundLayer(id: id, source: .noise(.blue), volume: 0.55)
        renderer.update(layers: [blue], masterGain: 1)
        let transition = render(renderer: renderer, frameCount: 256)
        XCTAssertEqual(renderer.runtimeCountForTesting, 2)
        XCTAssertLessThan(abs((before.last ?? 0) - (transition.first ?? 0)), 0.75)

        _ = render(renderer: renderer, frameCount: 48_000)
        _ = render(renderer: renderer, frameCount: 1)
        XCTAssertEqual(renderer.runtimeCountForTesting, 1)
    }

    func testColdPlaybackFadesInInsteadOfExposingTheFirstSample() {
        let renderer = NoiseRenderer(ambientSessionSalt: 0)
        renderer.update(
            layers: [SoundLayer(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000085")!,
                source: .noise(.white),
                volume: 0.72,
                tone: 0.5,
                warmth: 0.2,
                width: 0.6
            )],
            masterGain: 1
        )

        let samples = render(renderer: renderer, frameCount: 9_600)
        let opening = rms(Array(samples.prefix(32)))
        let settled = rms(Array(samples.suffix(2_400)))
        XCTAssertGreaterThan(settled, 0.02)
        XCTAssertLessThan(
            opening,
            settled * 0.08,
            "A newly-created source must enter through the short anti-click ramp"
        )
    }

    func testAmbientLoopUsesEqualPowerOverlapAndSkipsTheRepeatedHead() {
        XCTAssertTrue(AmbientLoopPolicy.supportsRandomStart(.rain))
        XCTAssertTrue(AmbientLoopPolicy.supportsRandomStart(.wind))
        XCTAssertTrue(AmbientLoopPolicy.supportsRandomStart(.summerNight))
        XCTAssertTrue(AmbientLoopPolicy.supportsRandomStart(.forestStream))
        XCTAssertTrue(AmbientLoopPolicy.supportsRandomStart(.campfire))
        XCTAssertTrue(AmbientLoopPolicy.supportsRandomStart(.forestMorning))
        XCTAssertTrue(AmbientLoopPolicy.supportsRandomStart(.airConditioner))
        XCTAssertTrue(AmbientLoopPolicy.supportsRandomStart(.quietCafe))
        XCTAssertTrue(AmbientLoopPolicy.supportsRandomStart(.warmLaundry))
        XCTAssertFalse(AmbientLoopPolicy.supportsRandomStart(.ocean))
        XCTAssertFalse(AmbientLoopPolicy.supportsRandomStart(.thunder))
        XCTAssertFalse(AmbientLoopPolicy.supportsRandomStart(.fan))
        XCTAssertFalse(AmbientLoopPolicy.supportsRandomStart(.train))
        XCTAssertFalse(AmbientLoopPolicy.supportsRandomStart(.cabin))
        let midpoint = AmbientLoopPolicy.overlapGains(progress: 0.5)
        XCTAssertEqual(
            midpoint.tail * midpoint.tail + midpoint.head * midpoint.head,
            1,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            AmbientLoopPolicy.wrappedFrame(1_000.75, frameCount: 1_000, crossfadeFrames: 120),
            120.75,
            accuracy: 0.0001
        )
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .fan), 1.165)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .train), 1.25)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .cabin), 2.5)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .airConditioner), 3.0)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .quietCafe), 2.5)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .warmLaundry), 3.0)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .summerNight), 1.5)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .forestStream), 1.0)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .campfire), 2.5)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .thunder), 2.0)
        XCTAssertEqual(AmbientLoopPolicy.crossfadeSeconds(for: .forestMorning), 1.5)
        XCTAssertEqual(
            AmbientLoopPolicy.crossfadeFrames(for: .cabin, sampleRate: 48_000, frameCount: 480_000),
            120_000
        )
        XCTAssertEqual(
            AmbientLoopPolicy.crossfadeFrames(for: .fan, sampleRate: 48_000, frameCount: 100),
            25,
            "Short/corrupt assets must cap the overlap at one quarter"
        )

        let firstStart = AmbientLoopPolicy.startFrame(
            seed: 11,
            frameCount: 1_000,
            crossfadeFrames: 120
        )
        let secondStart = AmbientLoopPolicy.startFrame(
            seed: 712,
            frameCount: 1_000,
            crossfadeFrames: 120
        )
        XCTAssertNotEqual(firstStart, secondStart)
        XCTAssertTrue((0..<880).contains(Int(firstStart)))
        XCTAssertTrue((0..<880).contains(Int(secondStart)))

        var overnightFrame = firstStart
        for _ in 0..<(8 * 60 * 60) {
            overnightFrame += 48_000
            if overnightFrame >= 2_880_000 {
                overnightFrame = AmbientLoopPolicy.wrappedFrame(
                    overnightFrame,
                    frameCount: 2_880_000,
                    crossfadeFrames: 26_400
                )
            }
            XCTAssertTrue(overnightFrame.isFinite)
            XCTAssertGreaterThanOrEqual(overnightFrame, 0)
            XCTAssertLessThan(overnightFrame, 2_880_000)
        }
    }

    func testWideProceduralNoiseUsesDecorrelatedBalancedStereo() {
        let renderer = NoiseRenderer()
        renderer.update(
            layers: [SoundLayer(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000084")!,
                source: .noise(.white),
                volume: 0.6,
                tone: 0.5,
                warmth: 0.2,
                width: 1
            )],
            masterGain: 1
        )
        _ = renderStereo(renderer: renderer, frameCount: 4_096)
        let stereo = renderStereo(renderer: renderer, frameCount: 48_000)
        XCTAssertEqual(rms(stereo.left), rms(stereo.right), accuracy: 0.01)
        XCTAssertLessThan(abs(correlation(stereo.left, stereo.right)), 0.98)
    }

    @MainActor
    func testCustomTimerFadeRecordsPendingPremiumAction() {
        let model = AppModel()
        model.requestTimer(minutes: 45, fadeMinutes: 20, isPro: false)
        XCTAssertEqual(
            model.pendingPremiumAction,
            .startTimer(minutes: 45, fadeMinutes: 20)
        )
        XCTAssertTrue(model.showPaywall)
    }

    @MainActor
    func testAbsoluteTimerFadeRecordsPendingPremiumAction() {
        let model = AppModel()
        let target = Date(timeIntervalSince1970: 1_800_000_000)
        model.requestTimer(endingAt: target, fadeMinutes: 20, isPro: false)
        XCTAssertEqual(
            model.pendingPremiumAction,
            .startTimerAt(endDate: target, fadeMinutes: 20)
        )
        XCTAssertTrue(model.showPaywall)
    }

    @MainActor
    func testProSceneIsGatedAndAuthoritativeFreeStateSanitizesCurrentMix() {
        let model = AppModel()
        let proSnapshot = SoundSceneSnapshot(
            id: UUID(),
            name: "Green Train",
            layers: [
                SoundLayer(source: .noise(.green)),
                SoundLayer(source: .ambient(.train))
            ],
            updatedAt: .now
        )
        XCTAssertTrue(proSnapshot.requiresPro)
        model.requestScene(proSnapshot, isPro: false)
        XCTAssertEqual(model.pendingPremiumAction, .playScene(proSnapshot))
        XCTAssertTrue(model.showPaywall)

        model.updateLayers(proSnapshot.layers)
        model.enforceFreeAccessIfNeeded(isEntitlementResolved: false, isPro: false)
        XCTAssertTrue(model.layers.contains { $0.source.isPro })
        model.enforceFreeAccessIfNeeded(isEntitlementResolved: true, isPro: false)
        XCTAssertFalse(model.layers.contains { $0.source.isPro })
        XCTAssertLessThanOrEqual(model.layers.count, 2)
    }

    @MainActor
    func testPlayingSceneUsesSavedNameAndRestoresMasterVolume() {
        let model = AppModel()
        let snapshot = SoundSceneSnapshot(
            id: UUID(),
            name: "Window Seat",
            layers: ListeningPreset.quietCabin.layers,
            masterVolume: 0.42,
            updatedAt: .now
        )
        model.playScene(snapshot)
        XCTAssertEqual(model.currentTitle, "Window Seat")
        XCTAssertEqual(model.activeSceneIdentifier, snapshot.id)
        XCTAssertEqual(model.audio.masterVolume, 0.42, accuracy: 0.0001)
        model.audio.pause()
    }

    func testShortcutRequestRoundTrip() {
        _ = ShortcutRequestStore.takePendingRequest()
        ShortcutRequestStore.request(.softFocus)
        XCTAssertEqual(
            ShortcutRequestStore.takePendingRequest(),
            .preset(.softFocus)
        )
        let id = UUID()
        ShortcutRequestStore.request(savedSceneID: id)
        XCTAssertEqual(ShortcutRequestStore.takePendingRequest(), .savedScene(id))
        XCTAssertNil(ShortcutRequestStore.takePendingRequest())
    }

    @MainActor
    func testControlOpenIntentQueuesPresetForHostApp() async throws {
        _ = ShortcutRequestStore.takePendingRequest()
        let intent = OpenDriftControlIntent(target: .softFocus)
        _ = try await intent.perform()
        XCTAssertEqual(
            ShortcutRequestStore.takePendingRequest(),
            .preset(.softFocus)
        )
    }

    @MainActor
    func testRemoteSceneNavigationWrapsAcrossSavedScenes() {
        let model = AppModel()
        let first = SoundSceneSnapshot(
            id: UUID(),
            name: "First",
            layers: ListeningPreset.deepRest.layers,
            updatedAt: .now
        )
        let second = SoundSceneSnapshot(
            id: UUID(),
            name: "Second",
            layers: ListeningPreset.softFocus.layers,
            updatedAt: .now
        )
        model.updateRemoteScenes([first, second])
        model.playScene(first)
        model.playRemoteScene(offset: -1)
        XCTAssertEqual(model.activeSceneIdentifier, second.id)
        XCTAssertEqual(model.currentTitle, "Second")
        model.playRemoteScene(offset: 1)
        XCTAssertEqual(model.activeSceneIdentifier, first.id)
        model.audio.pause()
    }

    @MainActor
    func testSleepTimerFadesAndFinishesUsingContinuousTime() async throws {
        let timer = SleepTimerController()
        var fades: [Double] = []
        var didFinish = false

        timer.startForTesting(seconds: 0.45, fadeSeconds: 0.30) { progress in
            fades.append(progress)
        } onFinish: {
            didFinish = true
        }

        XCTAssertTrue(timer.isActive)
        try await Task.sleep(for: .milliseconds(850))
        XCTAssertTrue(didFinish)
        XCTAssertFalse(timer.isActive)
        XCTAssertNil(timer.endDate)
        XCTAssertEqual(fades.last, 0)
        XCTAssertTrue(fades.allSatisfy { (0...1).contains($0) })
        XCTAssertTrue(zip(fades, fades.dropFirst()).allSatisfy { earlier, later in
            later <= earlier + 0.000_001
        })
    }

    @MainActor
    func testSleepTimerCancellationResetsWithoutStoppingPlaybackCallback() {
        let timer = SleepTimerController()
        var didFinish = false
        var didReset = false
        timer.startForTesting(seconds: 10, fadeSeconds: 1) { _ in
        } onFinish: {
            didFinish = true
        }

        timer.cancel { didReset = true }
        XCTAssertFalse(timer.isActive)
        XCTAssertEqual(timer.remainingSeconds, 0)
        XCTAssertTrue(didReset)
        XCTAssertFalse(didFinish)
    }

    @MainActor
    func testPreviewCannotRestartPlaybackAfterTimerFinishes() async throws {
        let model = AppModel()
        model.audio.play()
        XCTAssertTrue(model.audio.isPlaying)

        model.sleepTimer.startForTesting(seconds: 0.30, fadeSeconds: 0.15) { progress in
            model.audio.setRuntimeGain(progress)
        } onFinish: {
            model.audio.pause()
            model.audio.resetRuntimeGain()
        }
        model.previewLockedSource(.ambient(.thunder), durationSeconds: 0.70)
        XCTAssertTrue(model.audio.isPlaying)

        try await Task.sleep(for: .milliseconds(1_100))
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertEqual(model.sleepTimer.completionCount, 1)
        XCTAssertNil(model.previewingSource)
        XCTAssertFalse(model.audio.isPlaying)
        XCTAssertEqual(model.audio.currentRuntimeGain, 1, accuracy: 0.0001)
        model.audio.stop()
    }

    @MainActor
    func testSleepTimerRestoresAnUnexpiredWallClockTarget() {
        let original = SleepTimerController()
        original.start(minutes: 1, fadeMinutes: 5) { _ in } onFinish: {}

        let restored = SleepTimerController()
        XCTAssertTrue(restored.restoreIfNeeded(onFade: { _ in }, onFinish: {}))
        XCTAssertTrue(restored.isActive)
        XCTAssertGreaterThan(restored.remainingSeconds, 50)
        XCTAssertLessThanOrEqual(restored.remainingSeconds, 60)

        original.cancel()
        restored.cancel()
    }

    @MainActor
    func testSleepTimerReportsExpirationWhileAppWasNotRunning() {
        let defaults = UserDefaults.standard
        let targetKey = "drift.timer.targetWallDate"
        let fadeSecondsKey = "drift.timer.fadeSeconds"
        let fadeMinutesKey = "drift.timer.fadeMinutes"
        defaults.set(Date().addingTimeInterval(-60).timeIntervalSince1970, forKey: targetKey)
        defaults.set(300.0, forKey: fadeSecondsKey)
        defaults.set(5, forKey: fadeMinutesKey)

        let restored = SleepTimerController()
        XCTAssertFalse(restored.restoreIfNeeded(onFade: { _ in }, onFinish: {}))
        XCTAssertTrue(restored.didExpireWhileAppWasNotRunning)
        XCTAssertEqual(restored.completionCount, 1)
        XCTAssertNil(defaults.object(forKey: targetKey))
        XCTAssertNil(defaults.object(forKey: fadeSecondsKey))
        XCTAssertNil(defaults.object(forKey: fadeMinutesKey))
    }

    @MainActor
    func testExpiredOfflineTimerSuppressesAutoPlayPreference() {
        let defaults = UserDefaults.standard
        let values: [String: Any] = [
            "drift.onboarding.completed": true,
            "drift.playback.autoPlayOnLaunch": true,
            "drift.timer.targetWallDate": Date().addingTimeInterval(-60).timeIntervalSince1970,
            "drift.timer.fadeSeconds": 300.0,
            "drift.timer.fadeMinutes": 5
        ]
        let previous = values.keys.reduce(into: [String: Any]()) { result, key in
            result[key] = defaults.object(forKey: key)
        }
        defer {
            for key in values.keys {
                if let value = previous[key] {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        }
        for (key, value) in values { defaults.set(value, forKey: key) }

        let model = AppModel()
        XCTAssertTrue(model.sleepTimer.didExpireWhileAppWasNotRunning)
        XCTAssertFalse(model.audio.isPlaying)
        model.audio.stop()
    }

    func testTimerScheduleSupportsOneMinuteAndNextClockOccurrence() {
        XCTAssertEqual(TimerSchedule.normalizedMinutes(0), 1)
        XCTAssertEqual(TimerSchedule.normalizedMinutes(1), 1)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(
            year: 2026, month: 8, day: 25, hour: 23, minute: 59
        ))!
        let midnight = calendar.date(from: DateComponents(
            year: 2026, month: 8, day: 25, hour: 0, minute: 0
        ))!
        let target = TimerSchedule.nextOccurrence(
            of: midnight,
            after: now,
            calendar: calendar
        )

        XCTAssertEqual(target.timeIntervalSince(now), 60, accuracy: 0.1)
        XCTAssertEqual(calendar.component(.day, from: target), 26)
    }

    @MainActor
    func testSleepTimerStartsAtAbsoluteWallClockTarget() {
        let timer = SleepTimerController()
        let target = Date().addingTimeInterval(90)
        timer.start(until: target, fadeMinutes: 5) { _ in } onFinish: {}

        XCTAssertTrue(timer.isActive)
        XCTAssertEqual(timer.endDate?.timeIntervalSince(target) ?? 10, 0, accuracy: 0.1)
        XCTAssertGreaterThan(timer.remainingSeconds, 89)
        XCTAssertLessThanOrEqual(timer.remainingSeconds, 90)
        XCTAssertEqual(timer.fadeMinutes, 2)
        timer.cancel()
    }

    func testInterruptionRecoveryRequiresEverySafetyCondition() {
        XCTAssertTrue(PlaybackRecoveryPolicy.shouldResumeAfterInterruption(
            wasPlayingBeforeInterruption: true,
            userStillWantsPlayback: true,
            resumeEnabled: true,
            systemShouldResume: true
        ))

        let rejectedConditions: [(Bool, Bool, Bool, Bool)] = [
            (false, true, true, true),
            (true, false, true, true),
            (true, true, false, true),
            (true, true, true, false)
        ]
        for condition in rejectedConditions {
            XCTAssertFalse(PlaybackRecoveryPolicy.shouldResumeAfterInterruption(
                wasPlayingBeforeInterruption: condition.0,
                userStillWantsPlayback: condition.1,
                resumeEnabled: condition.2,
                systemShouldResume: condition.3
            ))
        }
    }

    func testNowPlayingPresentationUsesOnlyAudibleSourcesAndPrefersAmbientArtwork() throws {
        let languageKey = "drift.language"
        let previousLanguage = UserDefaults.standard.object(forKey: languageKey)
        UserDefaults.standard.set("en", forKey: languageKey)
        defer {
            if let previousLanguage {
                UserDefaults.standard.set(previousLanguage, forKey: languageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: languageKey)
            }
        }
        var muted = SoundLayer(source: .noise(.white), volume: 0.7)
        muted.isMuted = true
        let layers = [
            SoundLayer(source: .noise(.pink), volume: 0.6),
            muted,
            SoundLayer(source: .unavailable("ambient.future"), volume: 0.9),
            SoundLayer(source: .ambient(.train), volume: 0.4),
            SoundLayer(source: .noise(.brown), volume: 0.3),
            SoundLayer(source: .ambient(.rain), volume: 0.2)
        ]

        let presentation = try XCTUnwrap(NowPlayingPresentation.make(
            sceneTitle: "Night train mix",
            layers: layers,
            timerSummary: "Ends 07:30 · fades 5 min",
            queueCount: 2,
            queueIndex: 8
        ))

        XCTAssertEqual(presentation.title, "Night train mix")
        XCTAssertEqual(presentation.sourceSummary, "Pink Noise · Night Train · Brown Noise")
        XCTAssertEqual(presentation.timerSummary, "Ends 07:30 · fades 5 min")
        XCTAssertEqual(presentation.lockScreenSubtitle, "Ends 07:30 · fades 5 min")
        XCTAssertFalse(presentation.isLiveStream)
        XCTAssertEqual(presentation.artworkSource, .ambient(.train))
        XCTAssertEqual(presentation.queueCount, 2)
        XCTAssertEqual(presentation.queueIndex, 1)
    }

    func testNowPlayingPresentationUsesMixAsLockScreenSubtitleWithoutTimer() throws {
        let presentation = try XCTUnwrap(NowPlayingPresentation.make(
            sceneTitle: "Soft rain",
            layers: [SoundLayer(source: .ambient(.rain))],
            timerSummary: nil,
            queueCount: 0,
            queueIndex: nil
        ))

        XCTAssertEqual(presentation.lockScreenSubtitle, presentation.sourceSummary)
    }

    func testNowPlayingPresentationRejectsAnInaudibleMix() {
        var muted = SoundLayer(source: .noise(.pink))
        muted.isMuted = true
        XCTAssertNil(NowPlayingPresentation.make(
            sceneTitle: "Silent",
            layers: [muted, SoundLayer(source: .unavailable("future"))],
            timerSummary: nil,
            queueCount: 0,
            queueIndex: 0
        ))
    }


    @MainActor
    private func routeController(
        currentPorts: @escaping () -> [AVAudioSession.Port] = { [.builtInSpeaker] }
    ) -> AudioEngineController {
        let suite = "DriftNoise.RouteTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return AudioEngineController(defaults: defaults, currentPorts: currentPorts)
    }

    @MainActor
    private func interrupt(
        _ type: AVAudioSession.InterruptionType,
        reason: AVAudioSession.InterruptionReason? = nil,
        shouldResume: Bool = false
    ) async throws {
        var info = [AVAudioSessionInterruptionTypeKey: type.rawValue]
        if let reason { info[AVAudioSessionInterruptionReasonKey] = reason.rawValue }
        if shouldResume {
            info[AVAudioSessionInterruptionOptionKey] = AVAudioSession.InterruptionOptions.shouldResume.rawValue
        }
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: info)
        try await Task.sleep(for: .milliseconds(65))
    }

    @MainActor
    func testHeadphoneLossDuringCallWithoutRouteNotificationHonorsPause() async throws {
        var ports: [AVAudioSession.Port] = [.bluetoothA2DP]
        let audio = routeController { ports }
        defer { audio.stop() }
        audio.pauseWhenHeadphonesDisconnect = true
        audio.play()
        XCTAssertTrue(audio.isPlaying)
        try await interrupt(.began, reason: .default)
        ports = [.builtInSpeaker]
        try await interrupt(.ended, shouldResume: true)
        audio.verifyPlaybackHealth()
        XCTAssertEqual(audio.output, .local)
        XCTAssertFalse(audio.isPlaying)
        XCTAssertEqual(audio.playbackHealth.lastEvent, .pausedForRouteChange)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
    }

    @MainActor
    func testReportedSystemInterruptionBlocksHeadsetHandoffUntilPermission() async throws {
        for allow in [false, true] {
            var ports: [AVAudioSession.Port] = [.headphones]
            let audio = routeController { ports }
            defer { audio.stop() }
            audio.play()
            XCTAssertFalse(audio.pauseWhenHeadphonesDisconnect)
            try await interrupt(.began, reason: .default)
            ports = [.builtInSpeaker]
            audio.handleRouteDisconnect(previousOutputTypes: [.headphones])
            try await Task.sleep(for: .milliseconds(190))
            XCTAssertFalse(audio.isPlaying)
            XCTAssertTrue(audio.isSessionInterrupted)
            try await interrupt(.ended, shouldResume: allow)
            try await Task.sleep(for: .milliseconds(300))
            audio.verifyPlaybackHealth()
            XCTAssertEqual(audio.isPlaying, allow)
            XCTAssertFalse(audio.isRouteHandoffInProgress)
        }
    }

    @MainActor
    func testDisabledInterruptionRecoveryCannotBeOverriddenByBluetoothRemoval() async throws {
        let audio = routeController()
        defer { audio.stop() }
        audio.resumeAfterInterruptionEnabled = false
        audio.play()
        try await interrupt(.began)
        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP])
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertFalse(audio.isPlaying)
        XCTAssertTrue(audio.isSessionInterrupted)
        try await interrupt(.ended, shouldResume: true)
        audio.verifyPlaybackHealth()
        XCTAssertFalse(audio.isPlaying)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
    }

    @MainActor
    func testHeadphoneToHeadphoneSwitchDoesNotPauseOrAdvertiseSpeaker() async throws {
        var ports: [AVAudioSession.Port] = [.headphones]
        let audio = routeController { ports }
        defer { audio.stop() }
        audio.pauseWhenHeadphonesDisconnect = true
        audio.play()
        XCTAssertEqual(audio.output, .headphones)
        ports = [.bluetoothLE]
        audio.handleRouteDisconnect(previousOutputTypes: [.headphones])
        try await Task.sleep(for: .milliseconds(260))
        XCTAssertTrue(audio.isPlaying)
        XCTAssertEqual(audio.output, .bluetooth)
        XCTAssertNil(audio.noticeMessage)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
    }

    @MainActor
    func testStandaloneRouteInterruptionUsesDisconnectSetting() async throws {
        for pause in [true, false] {
            let audio = routeController()
            defer { audio.stop() }
            audio.pauseWhenHeadphonesDisconnect = pause
            audio.play()
            try await interrupt(.began, reason: .routeDisconnected)
            try await Task.sleep(for: .milliseconds(240))
            XCTAssertEqual(audio.isPlaying, !pause)
            XCTAssertFalse(audio.isSessionInterrupted)
            XCTAssertFalse(audio.isRouteHandoffInProgress)
        }
    }

    @MainActor
    func testEnablingDisconnectPauseCancelsPendingHandoffAndKeepsRemoteControlsUsable() async throws {
        let audio = routeController()
        defer { audio.stop() }
        audio.play()
        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP])
        XCTAssertTrue(audio.isRouteHandoffInProgress)
        audio.pauseWhenHeadphonesDisconnect = true
        try await Task.sleep(for: .milliseconds(200))
        audio.verifyPlaybackHealth()
        XCTAssertFalse(audio.isPlaying)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
        XCTAssertEqual(audio.playbackHealth.lastEvent, .pausedForRouteChange)
        audio.play()
        XCTAssertNil(audio.noticeMessage)
        audio.pauseFromRemoteCommand()
        XCTAssertFalse(audio.isPlaying)
    }

    @MainActor
    func testExplicitPauseOrTimerStopCancelsQueuedSpeakerHandoff() async throws {
        let audio = routeController()
        defer { audio.stop() }
        audio.play()
        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP])
        audio.pause()
        try await Task.sleep(for: .milliseconds(250))
        audio.verifyPlaybackHealth()
        XCTAssertFalse(audio.isPlaying)
        XCTAssertEqual(audio.playbackHealth.lastEvent, .userPaused)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
        XCTAssertNil(audio.noticeMessage)
    }

    @MainActor
    func testMissedRemovalDetectedOnForegroundCannotRecoverToSpeaker() {
        var ports: [AVAudioSession.Port] = [.headphones]
        let audio = routeController { ports }
        defer { audio.stop() }
        audio.pauseWhenHeadphonesDisconnect = true
        audio.play()
        ports = [.builtInSpeaker]
        audio.verifyPlaybackHealth()
        XCTAssertFalse(audio.isPlaying)
        XCTAssertEqual(audio.playbackHealth.lastEvent, .pausedForRouteChange)
    }

    @MainActor
    func testIdleInterruptionDoesNotOverwriteExplicitPauseHealth() async throws {
        let audio = routeController()
        audio.pause()

        NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(40))

        XCTAssertEqual(audio.playbackHealth.lastEvent, .userPaused)
    }

    @MainActor
    func testIdleRouteDisconnectDoesNotOverwriteExplicitPauseHealth() async throws {
        let audio = routeController()
        audio.pause()

        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [
                AVAudioSessionRouteChangeReasonKey:
                    AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(40))

        XCTAssertEqual(audio.playbackHealth.lastEvent, .userPaused)
        XCTAssertNil(audio.noticeMessage)
    }

    @MainActor
    func testRouteDisconnectKeepsPlaybackAliveWhenSpeakerHandoffIsEnabled() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = false
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [
                AVAudioSessionRouteChangeReasonKey:
                    AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(420))

        XCTAssertTrue(audio.isPlaying)
        XCTAssertEqual(
            audio.noticeMessage,
            AppLocalization.string("Audio continued on the available output.")
        )
        audio.stop()
    }

    @MainActor
    func testAirPodsCasePauseBeforeDisconnectHandsPlaybackToSpeaker() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = false
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        // AirPods commonly send MPRemoteCommandCenter pause first, followed by
        // oldDeviceUnavailable once the case has taken the Bluetooth route down.
        audio.pauseFromRemoteCommand()
        XCTAssertFalse(audio.isPlaying)
        XCTAssertTrue(audio.isRemotePauseDecisionPending)

        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP])
        XCTAssertFalse(audio.isRemotePauseDecisionPending)
        XCTAssertTrue(audio.isRouteHandoffInProgress)
        try await Task.sleep(for: .milliseconds(180))

        XCTAssertTrue(audio.isPlaying)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
        XCTAssertEqual(
            audio.noticeMessage,
            AppLocalization.string("Audio continued on the available output.")
        )
        audio.stop()
    }

    @MainActor
    func testLateAirPodsAutoPauseCannotCancelAnActiveRouteHandoff() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = false
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        // Other Bluetooth stacks publish the same two events in reverse order.
        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP])
        XCTAssertTrue(audio.isRouteHandoffInProgress)
        audio.pauseFromRemoteCommand()
        XCTAssertFalse(audio.isRemotePauseDecisionPending)
        try await Task.sleep(for: .milliseconds(420))

        XCTAssertTrue(audio.isPlaying)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
        audio.stop()
    }

    @MainActor
    func testAirPodsAutoPauseRemainsPausedWhenDisconnectPauseIsEnabled() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = true
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        audio.pauseFromRemoteCommand()
        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP])
        try await Task.sleep(for: .milliseconds(420))

        XCTAssertFalse(audio.isRemotePauseDecisionPending)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
        XCTAssertFalse(audio.isPlaying)
        XCTAssertEqual(
            audio.noticeMessage,
            AppLocalization.string("Audio paused when headphones disconnected.")
        )
        audio.stop()
    }

    @MainActor
    func testGenuineRemotePauseDoesNotRestartWithoutRouteRemoval() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = false
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        audio.pauseFromRemoteCommand()
        XCTAssertTrue(audio.isRemotePauseDecisionPending)
        try await Task.sleep(for: .milliseconds(5_200))

        XCTAssertFalse(audio.isRemotePauseDecisionPending)
        XCTAssertFalse(audio.isPlaying)
        audio.verifyPlaybackHealth()
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertFalse(audio.isPlaying)
        audio.stop()
    }

    @MainActor
    func testConfirmedBluetoothDisconnectRepairsStaleInterruptionAndContinues() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = false
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(audio.isSessionInterrupted)
        XCTAssertFalse(audio.isPlaying)

        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP])
        try await Task.sleep(for: .milliseconds(450))

        XCTAssertFalse(audio.isSessionInterrupted)
        XCTAssertTrue(audio.isPlaying)
        XCTAssertEqual(
            audio.noticeMessage,
            AppLocalization.string("Audio continued on the available output.")
        )
        audio.stop()
    }

    @MainActor
    func testBluetoothHandoffSurvivesInterruptionEndWithoutShouldResume() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = false
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        let center = NotificationCenter.default
        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(70))
        XCTAssertFalse(audio.isPlaying)

        audio.handleRouteDisconnect(previousOutputTypes: [.bluetoothA2DP])
        XCTAssertTrue(audio.isRouteHandoffInProgress)

        // Real Bluetooth removals commonly end without shouldResume. The
        // route-handoff state must preserve the user's play intent anyway.
        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                AVAudioSessionInterruptionOptionKey: 0
            ]
        )
        try await Task.sleep(for: .milliseconds(420))

        XCTAssertFalse(audio.isSessionInterrupted)
        XCTAssertFalse(audio.isRouteHandoffInProgress)
        XCTAssertTrue(audio.isPlaying)
        XCTAssertNil(audio.lastError)
        audio.stop()
    }

    @MainActor
    func testMissingPreviousRouteStillHandoffsAfterInterruptionEnds() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = false
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        let center = NotificationCenter.default
        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(70))

        audio.handleRouteDisconnect(previousOutputTypes: [])
        try await Task.sleep(for: .milliseconds(280))
        XCTAssertTrue(audio.isRouteHandoffInProgress)
        XCTAssertFalse(audio.isPlaying)

        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                AVAudioSessionInterruptionOptionKey: 0
            ]
        )
        try await Task.sleep(for: .milliseconds(420))

        XCTAssertFalse(audio.isRouteHandoffInProgress)
        XCTAssertTrue(audio.isPlaying)
        audio.stop()
    }

    @MainActor
    func testExplicitPlayRetriesAStaleInterruptionInsteadOfDoingNothing() async throws {
        let audio = routeController()
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(audio.isSessionInterrupted)
        XCTAssertFalse(audio.isPlaying)

        audio.play()
        try await Task.sleep(for: .milliseconds(160))

        XCTAssertFalse(audio.isSessionInterrupted)
        XCTAssertTrue(audio.isPlaying)
        XCTAssertNil(audio.lastError)
        audio.stop()
    }

    @MainActor
    func testAutomaticRecoveryWaitsForInterruptionToEnd() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = false
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        let center = NotificationCenter.default
        let beganInfo: [AnyHashable: Any] = [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
        ]
        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: beganInfo
        )
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(audio.isSessionInterrupted)
        XCTAssertFalse(audio.isPlaying)

        // A duplicate began notification must not erase the original intent.
        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: beganInfo
        )
        audio.verifyPlaybackHealth()
        center.post(
            name: AVAudioSession.mediaServicesWereResetNotification,
            object: nil
        )
        center.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [
                AVAudioSessionRouteChangeReasonKey:
                    AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertTrue(audio.isSessionInterrupted)
        XCTAssertFalse(audio.isPlaying)
        XCTAssertNil(audio.noticeMessage)

        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                AVAudioSessionInterruptionOptionKey:
                    AVAudioSession.InterruptionOptions.shouldResume.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(audio.isSessionInterrupted)
        XCTAssertTrue(audio.isPlaying)
        audio.stop()
    }

    @MainActor
    func testHeadphoneDisconnectDuringInterruptionCancelsSpeakerResume() async throws {
        let audio = routeController()
        audio.pauseWhenHeadphonesDisconnect = true
        audio.play()
        XCTAssertTrue(audio.isPlaying)

        let center = NotificationCenter.default
        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(audio.isSessionInterrupted)
        XCTAssertFalse(audio.isPlaying)

        center.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [
                AVAudioSessionRouteChangeReasonKey:
                    AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertNotNil(audio.noticeMessage)

        center.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
                AVAudioSessionInterruptionOptionKey:
                    AVAudioSession.InterruptionOptions.shouldResume.rawValue
            ]
        )
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertFalse(audio.isSessionInterrupted)
        XCTAssertFalse(audio.isPlaying)
        audio.stop()
    }

    func testSoundCharacterPresetsAreOrderedAndPreserveLayerIdentityAndMix() {
        let identifier = UUID(uuidString: "00000000-0000-0000-0000-000000000099")!
        let original = SoundLayer(
            id: identifier,
            source: .ambient(.cabin),
            volume: 0.37,
            tone: 0.99,
            warmth: 0.01,
            width: 0.83,
            isMuted: true
        )

        let deep = SoundCharacterPreset.deep.apply(to: [original])[0]
        let natural = SoundCharacterPreset.natural.apply(to: [original])[0]
        let clear = SoundCharacterPreset.clear.apply(to: [original])[0]

        XCTAssertLessThan(deep.tone, natural.tone)
        XCTAssertLessThan(natural.tone, clear.tone)
        XCTAssertGreaterThan(deep.warmth, natural.warmth)
        XCTAssertGreaterThan(natural.warmth, clear.warmth)
        XCTAssertEqual(natural.tone, AmbientKind.cabin.defaultTone, accuracy: 0.0001)
        XCTAssertEqual(natural.warmth, AmbientKind.cabin.defaultWarmth, accuracy: 0.0001)

        for transformed in [deep, natural, clear] {
            XCTAssertEqual(transformed.id, identifier)
            XCTAssertEqual(transformed.source, original.source)
            XCTAssertEqual(transformed.volume, original.volume)
            XCTAssertEqual(transformed.width, original.width)
            XCTAssertEqual(transformed.isMuted, original.isMuted)
            XCTAssertTrue((0...1).contains(transformed.tone))
            XCTAssertTrue((0...1).contains(transformed.warmth))
        }

        XCTAssertEqual(SoundCharacterPreset.matching([deep]), .deep)
        XCTAssertEqual(SoundCharacterPreset.matching([natural]), .natural)
        XCTAssertEqual(SoundCharacterPreset.matching([clear]), .clear)
    }

    func testSoundCharacterRequiresEveryLayerToMatchButIgnoresVolumeWidthAndMute() {
        var mix = SoundCharacterPreset.deep.apply(to: ListeningPreset.deepRest.layers)
        mix[0].volume = 0.2
        mix[0].width = 0.82
        mix[1].isMuted = true
        XCTAssertEqual(SoundCharacterPreset.matching(mix), .deep)
        mix[1].warmth -= 0.01
        XCTAssertNil(SoundCharacterPreset.matching(mix))
        mix = SoundCharacterPreset.natural.apply(to: mix)
        mix[0].tone += 0.01
        XCTAssertNil(SoundCharacterPreset.matching(mix))
        XCTAssertNil(SoundCharacterPreset.matching([]))
    }

    func testTimerRoutinePersistsDurationAndRepeatsClockTime() throws {
        let duration = TimerRoutine.duration(minutes: 0, fadeMinutes: 10)
        XCTAssertEqual(duration.minutes, 1)
        XCTAssertEqual(duration.fadeMinutes, 10)
        XCTAssertEqual(
            try JSONDecoder().decode(
                TimerRoutine.self,
                from: JSONEncoder().encode(duration)
            ),
            duration
        )

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let chosen = calendar.date(bySettingHour: 22, minute: 35, second: 0, of: now)!
        let clock = TimerRoutine.clockTime(chosen, fadeMinutes: 5, calendar: calendar)
        let next = clock.nextEndDate(after: now, calendar: calendar)
        let components = calendar.dateComponents([.hour, .minute], from: next)
        XCTAssertEqual(components.hour, 22)
        XCTAssertEqual(components.minute, 35)
        XCTAssertGreaterThan(next, now)
        XCTAssertLessThanOrEqual(next.timeIntervalSince(now), 24 * 60 * 60)
    }

    @MainActor
    func testSystemControlURLAcceptsOnlyKnownPlaybackRoutes() {
        let model = AppModel()
        model.audio.stop()
        let originalLayers = model.layers

        model.handleSystemControlURL(
            URL(string: "https://example.com/play/deepRest")!,
            isPro: false
        )
        XCTAssertEqual(model.layers, originalLayers)
        XCTAssertFalse(model.audio.isPlaying)

        model.handleSystemControlURL(
            URL(string: "driftnoise://play/deepRest")!,
            isPro: false
        )
        defer { model.audio.stop() }
        let expected = ListeningPreset.deepRest.layers
        XCTAssertEqual(model.layers.map(\.source), expected.map(\.source))
        XCTAssertEqual(model.layers.map(\.volume), expected.map(\.volume))
        XCTAssertEqual(model.layers.map(\.tone), expected.map(\.tone))
        XCTAssertEqual(model.layers.map(\.warmth), expected.map(\.warmth))
        XCTAssertEqual(model.layers.map(\.width), expected.map(\.width))
        XCTAssertEqual(model.selectedTab, .listen)
        XCTAssertTrue(model.audio.isPlaying)
    }

    private func render(source: SoundSource, frameCount: AVAudioFrameCount) -> [Float] {
        let renderer = NoiseRenderer(ambientSessionSalt: 0)
        let deterministicID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let layer = SoundLayer(id: deterministicID, source: source, volume: 1, tone: 0.5, warmth: 0, width: 0)
        renderer.prepareAmbientSamples(for: [layer])
        renderer.update(
            layers: [layer],
            masterGain: 1
        )
        return render(renderer: renderer, frameCount: frameCount)
    }

    private func renderCalibratedNoise(_ kind: NoiseKind, frameCount: AVAudioFrameCount) -> [Float] {
        let renderer = NoiseRenderer()
        let layer = SoundLayer(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000031")!,
            source: .noise(kind),
            volume: kind.mixVolume,
            tone: kind.defaultTone,
            warmth: kind.defaultWarmth,
            width: kind.defaultWidth
        )
        renderer.update(layers: [layer], masterGain: 1)
        return render(renderer: renderer, frameCount: frameCount)
    }

    private func render(renderer: NoiseRenderer, frameCount: AVAudioFrameCount) -> [Float] {
        renderStereo(renderer: renderer, frameCount: frameCount).left
    }

    private func renderStereo(
        renderer: NoiseRenderer,
        frameCount: AVAudioFrameCount
    ) -> (left: [Float], right: [Float]) {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        renderer.render(
            frameCount: frameCount,
            audioBufferList: UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        )
        guard let channels = buffer.floatChannelData else { return ([], []) }
        return (
            Array(UnsafeBufferPointer(start: channels[0], count: Int(frameCount))),
            Array(UnsafeBufferPointer(start: channels[1], count: Int(frameCount)))
        )
    }

    private func rms(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let power = samples.reduce(Float.zero) { $0 + $1 * $1 } / Float(samples.count)
        return sqrt(power)
    }

    private func mean(_ samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        return samples.reduce(0, +) / Float(samples.count)
    }

    private func correlation(_ lhs: [Float], _ rhs: [Float]) -> Float {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return 1 }
        let lhsMean = mean(lhs)
        let rhsMean = mean(rhs)
        var numerator: Float = 0
        var lhsPower: Float = 0
        var rhsPower: Float = 0
        for index in lhs.indices {
            let left = lhs[index] - lhsMean
            let right = rhs[index] - rhsMean
            numerator += left * right
            lhsPower += left * left
            rhsPower += right * right
        }
        return numerator / max(sqrt(lhsPower * rhsPower), 0.000_001)
    }

    private func welchSlope(_ samples: [Float], sampleRate: Float = 48_000) -> Float {
        let segmentSize = 4_096
        let hop = segmentSize / 2
        let half = segmentSize / 2
        let log2Size = vDSP_Length(log2(Float(segmentSize)))
        guard samples.count >= segmentSize,
              let setup = vDSP_create_fftsetup(log2Size, FFTRadix(kFFTRadix2)) else {
            return .nan
        }
        defer { vDSP_destroy_fftsetup(setup) }

        var window = [Float](repeating: 0, count: segmentSize)
        vDSP_hann_window(&window, vDSP_Length(segmentSize), Int32(vDSP_HANN_NORM))
        var accumulated = [Float](repeating: 0, count: half)
        var segmentCount: Float = 0

        var start = 0
        while start + segmentSize <= samples.count {
            var windowed = [Float](repeating: 0, count: segmentSize)
            samples.withUnsafeBufferPointer { sampleBuffer in
                window.withUnsafeBufferPointer { windowBuffer in
                    vDSP_vmul(
                        sampleBuffer.baseAddress! + start, 1,
                        windowBuffer.baseAddress!, 1,
                        &windowed, 1,
                        vDSP_Length(segmentSize)
                    )
                }
            }
            var real = [Float](repeating: 0, count: half)
            var imaginary = [Float](repeating: 0, count: half)
            real.withUnsafeMutableBufferPointer { realBuffer in
                imaginary.withUnsafeMutableBufferPointer { imaginaryBuffer in
                    var split = DSPSplitComplex(
                        realp: realBuffer.baseAddress!,
                        imagp: imaginaryBuffer.baseAddress!
                    )
                    windowed.withUnsafeBufferPointer { buffer in
                        buffer.baseAddress!.withMemoryRebound(
                            to: DSPComplex.self,
                            capacity: half
                        ) { complex in
                            vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2Size, FFTDirection(FFT_FORWARD))
                    var magnitudes = [Float](repeating: 0, count: half)
                    vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(half))
                    for index in accumulated.indices {
                        accumulated[index] += magnitudes[index]
                    }
                }
            }
            segmentCount += 1
            start += hop
        }

        guard segmentCount > 0 else { return .nan }
        var x: [Float] = []
        var y: [Float] = []
        for bin in 1..<half {
            let frequency = Float(bin) * sampleRate / Float(segmentSize)
            guard frequency >= 100, frequency <= 10_000 else { continue }
            let power = max(accumulated[bin] / segmentCount, 1e-20)
            x.append(log2(frequency))
            y.append(10 * log10(power))
        }
        let xMean = mean(x)
        let yMean = mean(y)
        var numerator: Float = 0
        var denominator: Float = 0
        for (xValue, yValue) in zip(x, y) {
            numerator += (xValue - xMean) * (yValue - yMean)
            denominator += (xValue - xMean) * (xValue - xMean)
        }
        return numerator / max(denominator, 1e-12)
    }

    private func roughness(_ samples: [Float]) -> Float {
        guard samples.count > 1 else { return 0 }
        let differences = zip(samples.dropFirst(), samples).map { next, previous in
            next - previous
        }
        return rms(differences) / max(rms(samples), 0.000_001)
    }

    private func harmonicProminence(_ samples: [Float], frequencies: [Float]) -> Float {
        let signal = frequencies.map { goertzelPower(samples, frequency: $0, sampleRate: 48_000) }
            .reduce(0, +) / Float(max(frequencies.count, 1))
        let referenceFrequencies = frequencies.flatMap { [$0 - 7, $0 + 7] }
        let reference = referenceFrequencies.map {
            goertzelPower(samples, frequency: $0, sampleRate: 48_000)
        }.reduce(0, +) / Float(max(referenceFrequencies.count, 1))
        return 10 * log10(max(signal, 1e-20) / max(reference, 1e-20))
    }

    private func envelopePulseProminence(_ samples: [Float], frequency: Float) -> Float {
        let windowSize = 480
        let envelope = stride(from: 0, to: samples.count - windowSize, by: windowSize).map { start in
            rms(Array(samples[start..<(start + windowSize)]))
        }
        let meanEnvelope = mean(envelope)
        let centered = envelope.map { $0 - meanEnvelope }
        let signal = goertzelPower(centered, frequency: frequency, sampleRate: 100)
        let reference = [frequency - 0.35, frequency + 0.35].map {
            goertzelPower(centered, frequency: $0, sampleRate: 100)
        }.reduce(0, +) * 0.5
        return 10 * log10(max(signal, 1e-20) / max(reference, 1e-20))
    }

    private func goertzelPower(
        _ samples: [Float],
        frequency: Float,
        sampleRate: Float
    ) -> Float {
        guard !samples.isEmpty, frequency > 0, frequency < sampleRate * 0.5 else { return 0 }
        let coefficient = 2 * cos(2 * Float.pi * frequency / sampleRate)
        var previous: Float = 0
        var previous2: Float = 0
        for sample in samples {
            let current = sample + coefficient * previous - previous2
            previous2 = previous
            previous = current
        }
        return max(previous2 * previous2 + previous * previous - coefficient * previous * previous2, 0)
            / Float(samples.count * samples.count)
    }

    private func spectralBandProfile(_ samples: [Float], sampleRate: Float = 48_000) -> [Float] {
        let size = 65_536
        let half = size / 2
        guard samples.count >= size,
              let setup = vDSP_create_fftsetup(vDSP_Length(log2(Float(size))), FFTRadix(kFFTRadix2)) else {
            return [.nan, .nan, .nan]
        }
        defer { vDSP_destroy_fftsetup(setup) }

        var window = [Float](repeating: 0, count: size)
        vDSP_hann_window(&window, vDSP_Length(size), Int32(vDSP_HANN_NORM))
        let input = Array(samples.suffix(size))
        var windowed = [Float](repeating: 0, count: size)
        vDSP_vmul(input, 1, window, 1, &windowed, 1, vDSP_Length(size))

        var real = [Float](repeating: 0, count: half)
        var imaginary = [Float](repeating: 0, count: half)
        var magnitudes = [Float](repeating: 0, count: half)
        real.withUnsafeMutableBufferPointer { realBuffer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryBuffer in
                var split = DSPSplitComplex(realp: realBuffer.baseAddress!, imagp: imaginaryBuffer.baseAddress!)
                windowed.withUnsafeBufferPointer { buffer in
                    buffer.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
                        vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, vDSP_Length(log2(Float(size))), FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(half))
            }
        }

        let bands: [ClosedRange<Float>] = [80...250, 500...2_000, 5_000...12_000]
        let decibels = bands.map { band -> Float in
            var total: Float = 0
            var count: Float = 0
            for bin in 1..<half {
                let frequency = Float(bin) * sampleRate / Float(size)
                guard band.contains(frequency) else { continue }
                total += magnitudes[bin]
                count += 1
            }
            return 10 * log10(max(total / max(count, 1), 1e-20))
        }
        let reference = decibels.reduce(0, +) / Float(decibels.count)
        return decibels.map { $0 - reference }
    }
}
