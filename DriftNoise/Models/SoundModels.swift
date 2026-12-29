import Foundation
import SwiftUI

enum NoiseKind: String, CaseIterable, Codable, Identifiable, Hashable {
    case white
    case pink
    case brown
    case green
    case grey
    case blue

    var id: String { rawValue }

    var name: String {
        switch self {
        case .white: AppLocalization.string("White")
        case .pink: AppLocalization.string("Pink")
        case .brown: AppLocalization.string("Brown")
        case .green: AppLocalization.string("Green")
        case .grey: AppLocalization.string("Grey")
        case .blue: AppLocalization.string("Blue")
        }
    }

    var displayName: String {
        switch self {
        case .white: AppLocalization.string("White Noise")
        case .pink: AppLocalization.string("Pink Noise")
        case .brown: AppLocalization.string("Brown Noise")
        case .green: AppLocalization.string("Green Noise")
        case .grey: AppLocalization.string("Grey Noise")
        case .blue: AppLocalization.string("Blue Noise")
        }
    }

    var subtitle: String {
        switch self {
        case .white: AppLocalization.string("Bright & even")
        case .pink: AppLocalization.string("Soft & balanced")
        case .brown: AppLocalization.string("Deep & steady")
        case .green: AppLocalization.string("Natural & centered")
        case .grey: AppLocalization.string("Perceptually even")
        case .blue: AppLocalization.string("Crisp & airy")
        }
    }

    var symbol: String {
        switch self {
        case .white: "waveform.path"
        case .pink: "waveform"
        case .brown: "water.waves"
        case .green: "leaf.fill"
        case .grey: "circle.grid.cross"
        case .blue: "wind"
        }
    }

    var isPro: Bool { ![.white, .pink, .brown].contains(self) }

    /// Listening defaults are intentionally different for every color. The
    /// renderer still produces the canonical spectrum; these values keep the
    /// shared tone controls from making adjacent colors sound alike on phones.
    var mixVolume: Double {
        switch self {
        case .white: 0.56
        case .pink: 0.68
        case .brown: 0.76
        case .green: 0.70
        case .grey: 0.62
        case .blue: 0.50
        }
    }

    var defaultTone: Double {
        switch self {
        case .white: 0.72
        case .pink: 0.52
        case .brown: 0.24
        case .green: 0.40
        case .grey: 0.58
        case .blue: 0.84
        }
    }

    var defaultWarmth: Double {
        switch self {
        case .white: 0.12
        case .pink: 0.34
        case .brown: 0.72
        case .green: 0.42
        case .grey: 0.22
        case .blue: 0.06
        }
    }

    var defaultWidth: Double {
        switch self {
        case .brown: 0.28
        case .green: 0.44
        case .pink, .grey: 0.50
        case .white: 0.58
        case .blue: 0.66
        }
    }

    var color: Color {
        switch self {
        case .white: Color(red: 0.72, green: 0.81, blue: 0.94)
        case .pink: Color(red: 0.96, green: 0.65, blue: 0.72)
        case .brown: Color(red: 0.84, green: 0.64, blue: 0.42)
        case .green: Color(red: 0.52, green: 0.82, blue: 0.69)
        case .grey: Color(red: 0.70, green: 0.73, blue: 0.80)
        case .blue: Color(red: 0.63, green: 0.57, blue: 0.90)
        }
    }

}

enum AmbientKind: String, CaseIterable, Codable, Identifiable, Hashable {
    case rain
    case thunder
    case ocean
    case wind
    case summerNight = "summer_night"
    case forestStream = "forest_stream"
    case campfire
    case forestMorning = "forest_morning"
    case fan
    case train
    case cabin
    case airConditioner = "air_conditioner"
    case quietCafe = "quiet_cafe"
    case warmLaundry = "warm_laundry"

    var id: String { rawValue }

    /// Library order follows the broad popularity pattern for sleep sounds:
    /// steady rain and ocean first, then storm/fire, followed by water,
    /// woodland and wind. Keep this independent from `allCases`, whose order
    /// is also used by the real-time render command codec.
    static func libraryKinds(in group: AmbientGroup) -> [AmbientKind] {
        switch group {
        case .nature:
            [.rain, .ocean, .thunder, .campfire, .forestStream, .summerNight, .forestMorning, .wind]
        case .places:
            [.airConditioner, .quietCafe, .warmLaundry, .fan, .train, .cabin]
        }
    }

    var name: String {
        switch self {
        case .rain: AppLocalization.string("Soft Rain")
        case .thunder: AppLocalization.string("Distant Thunder")
        case .ocean: AppLocalization.string("Ocean Low Tide")
        case .wind: AppLocalization.string("Night Wind")
        case .summerNight: AppLocalization.string("Summer Night")
        case .forestStream: AppLocalization.string("Forest Stream")
        case .campfire: AppLocalization.string("Warm Campfire")
        case .forestMorning: AppLocalization.string("Morning Forest")
        case .fan: AppLocalization.string("Box Fan")
        case .train: AppLocalization.string("Night Train")
        case .cabin: AppLocalization.string("Quiet Cabin")
        case .airConditioner: AppLocalization.string("Air Conditioner")
        case .quietCafe: AppLocalization.string("Café")
        case .warmLaundry: AppLocalization.string("Warm Laundry")
        }
    }

    var subtitle: String {
        switch self {
        case .rain: AppLocalization.string("Fine, steady rainfall")
        case .thunder: AppLocalization.string("Distant low rumbles")
        case .ocean: AppLocalization.string("Slow rolling surf")
        case .wind: AppLocalization.string("Soft moving air")
        case .summerNight: AppLocalization.string("Crickets beneath the stars")
        case .forestStream: AppLocalization.string("Gentle water over stones")
        case .campfire: AppLocalization.string("Soft crackles and glowing embers")
        case .forestMorning: AppLocalization.string("Birdsong at first light")
        case .fan: AppLocalization.string("Even mechanical hum")
        case .train: AppLocalization.string("Low rhythmic motion")
        case .cabin: AppLocalization.string("Steady travel hush")
        case .airConditioner: AppLocalization.string("Low cooling hum")
        case .quietCafe: AppLocalization.string("Lively conversation and clinking cups")
        case .warmLaundry: AppLocalization.string("Steady tumbling comfort")
        }
    }

    var group: AmbientGroup {
        switch self {
        case .rain, .thunder, .ocean, .wind, .summerNight, .forestStream, .campfire, .forestMorning: .nature
        case .fan, .train, .cabin, .airConditioner, .quietCafe, .warmLaundry: .places
        }
    }

    var isPro: Bool { self != .rain }

    var symbol: String {
        switch self {
        case .rain: "cloud.rain.fill"
        case .thunder: "cloud.bolt.rain.fill"
        case .ocean: "water.waves"
        case .wind: "wind"
        case .summerNight: "moon.stars.fill"
        case .forestStream: "drop.fill"
        case .campfire: "flame.fill"
        case .forestMorning: "bird.fill"
        case .fan: "fan.fill"
        case .train: "tram.fill"
        case .cabin: "airplane"
        case .airConditioner: "snowflake"
        case .quietCafe: "cup.and.saucer.fill"
        case .warmLaundry: "washer.fill"
        }
    }

    var audioAssetName: String { rawValue }

    var recordingAttribution: String {
        switch self {
        case .rain: "BonnyOrbit · Light rain on street"
        case .thunder: "richwise · Distant Thunder"
        case .ocean: "Noted451 · Atlantic Ocean Waves"
        case .wind: "NomadApe · Wind through trees"
        case .summerNight: "widgetstudios · Night Woods"
        case .forestStream: "BurghRecords · Gentle Stream"
        case .campfire: "Spandau · campfire"
        case .forestMorning: "SamsterBirdies · Dawn chorus"
        case .fan: "cwca · Fans in a Room"
        case .train: "Mixigodo · Train ride (inside the car)"
        case .cabin: "FillSoko · Airbus A330-300 cabin"
        case .airConditioner: "CantikFrantik · RoomTone2"
        case .quietCafe: "priesjensen · People talking at cafe ambience"
        case .warmLaundry: "timgormly · Washing Machine 2"
        }
    }

    var recordingSourceURL: URL {
        let path: String
        switch self {
        case .rain: path = "BonnyOrbit/sounds/380651"
        case .thunder: path = "richwise/sounds/361401"
        case .ocean: path = "Noted451/sounds/531015"
        case .wind: path = "NomadApe/sounds/444921"
        case .summerNight: path = "widgetstudios/sounds/532301"
        case .forestStream: path = "BurghRecords/sounds/446019"
        case .campfire: path = "Spandau/sounds/40699"
        case .forestMorning: path = "SamsterBirdies/sounds/578523"
        case .fan: path = "cwca/sounds/671284"
        case .train: path = "Mixigodo/sounds/509145"
        case .cabin: path = "FillSoko/sounds/456092"
        case .airConditioner: path = "CantikFrantik/sounds/482878"
        case .quietCafe: path = "priesjensen/sounds/482990"
        case .warmLaundry: path = "timgormly/sounds/151269"
        }
        return URL(string: "https://freesound.org/people/\(path)/")!
    }

    var sceneAssetName: String {
        switch self {
        case .rain: "AmbientRainPhoto"
        case .thunder: "AmbientThunderPhoto"
        case .ocean: "AmbientOceanPhoto"
        case .wind: "AmbientWindPhoto"
        case .summerNight: "AmbientSummerNightPhoto"
        case .forestStream: "AmbientForestStreamPhoto"
        case .campfire: "AmbientCampfirePhoto"
        case .forestMorning: "AmbientForestMorningPhoto"
        case .fan: "AmbientFanPhoto"
        case .train: "AmbientTrainPhoto"
        case .cabin: "AmbientCabinPhoto"
        case .airConditioner: "AmbientAirConditionerPhoto"
        case .quietCafe: "AmbientQuietCafePhoto"
        case .warmLaundry: "AmbientWarmLaundryPhoto"
        }
    }

    var mixVolume: Double {
        switch self {
        case .rain: 0.85
        case .thunder: 0.93
        case .ocean: 0.88
        case .wind: 0.70
        case .summerNight: 0.78
        case .forestStream: 0.85
        case .campfire: 0.85
        case .forestMorning: 0.78
        case .fan: 0.85
        case .train: 0.73
        case .cabin: 0.85
        case .airConditioner: 0.82
        case .quietCafe: 0.76
        case .warmLaundry: 0.78
        }
    }

    var defaultTone: Double {
        switch self {
        case .rain: 0.58
        case .thunder: 0.24
        case .ocean: 0.34
        case .wind: 0.44
        case .summerNight: 0.64
        case .forestStream: 0.46
        case .campfire: 0.38
        case .forestMorning: 0.66
        case .fan: 0.42
        case .train: 0.30
        case .cabin: 0.36
        case .airConditioner: 0.34
        case .quietCafe: 0.56
        case .warmLaundry: 0.38
        }
    }

    var defaultWarmth: Double {
        switch self {
        case .rain: 0.40
        case .thunder: 0.76
        case .ocean: 0.66
        case .wind: 0.50
        case .summerNight: 0.40
        case .forestStream: 0.52
        case .campfire: 0.70
        case .forestMorning: 0.34
        case .fan: 0.58
        case .train: 0.72
        case .cabin: 0.68
        case .airConditioner: 0.72
        case .quietCafe: 0.42
        case .warmLaundry: 0.66
        }
    }

    var accentColor: Color {
        switch self {
        case .rain: Color(red: 0.42, green: 0.72, blue: 0.94)
        case .thunder: Color(red: 0.72, green: 0.66, blue: 1.00)
        case .ocean: Color(red: 0.28, green: 0.78, blue: 0.82)
        case .wind: Color(red: 0.68, green: 0.82, blue: 0.88)
        case .summerNight: Color(red: 0.58, green: 0.76, blue: 0.48)
        case .forestStream: Color(red: 0.34, green: 0.78, blue: 0.68)
        case .campfire: Color(red: 0.96, green: 0.56, blue: 0.30)
        case .forestMorning: Color(red: 0.86, green: 0.74, blue: 0.42)
        case .fan: Color(red: 0.84, green: 0.69, blue: 0.52)
        case .train: Color(red: 0.94, green: 0.60, blue: 0.36)
        case .cabin: Color(red: 0.66, green: 0.74, blue: 0.98)
        case .airConditioner: Color(red: 0.54, green: 0.76, blue: 0.92)
        case .quietCafe: Color(red: 0.90, green: 0.63, blue: 0.36)
        case .warmLaundry: Color(red: 0.86, green: 0.70, blue: 0.48)
        }
    }

    var sceneColors: [Color] {
        switch self {
        case .rain:
            [Color(red: 0.16, green: 0.27, blue: 0.39), Color(red: 0.35, green: 0.53, blue: 0.64)]
        case .thunder:
            [Color(red: 0.08, green: 0.09, blue: 0.20), Color(red: 0.24, green: 0.22, blue: 0.42)]
        case .ocean:
            [Color(red: 0.06, green: 0.35, blue: 0.47), Color(red: 0.24, green: 0.69, blue: 0.68)]
        case .wind:
            [Color(red: 0.28, green: 0.40, blue: 0.48), Color(red: 0.60, green: 0.72, blue: 0.75)]
        case .summerNight:
            [Color(red: 0.05, green: 0.13, blue: 0.13), Color(red: 0.20, green: 0.42, blue: 0.28)]
        case .forestStream:
            [Color(red: 0.05, green: 0.27, blue: 0.25), Color(red: 0.28, green: 0.62, blue: 0.48)]
        case .campfire:
            [Color(red: 0.16, green: 0.09, blue: 0.08), Color(red: 0.68, green: 0.29, blue: 0.14)]
        case .forestMorning:
            [Color(red: 0.26, green: 0.38, blue: 0.28), Color(red: 0.76, green: 0.72, blue: 0.48)]
        case .fan:
            [Color(red: 0.31, green: 0.27, blue: 0.25), Color(red: 0.64, green: 0.51, blue: 0.39)]
        case .train:
            [Color(red: 0.12, green: 0.13, blue: 0.20), Color(red: 0.48, green: 0.27, blue: 0.20)]
        case .cabin:
            [Color(red: 0.20, green: 0.30, blue: 0.52), Color(red: 0.65, green: 0.51, blue: 0.68)]
        case .airConditioner:
            [Color(red: 0.10, green: 0.22, blue: 0.36), Color(red: 0.48, green: 0.56, blue: 0.62)]
        case .quietCafe:
            [Color(red: 0.16, green: 0.10, blue: 0.08), Color(red: 0.55, green: 0.30, blue: 0.16)]
        case .warmLaundry:
            [Color(red: 0.17, green: 0.18, blue: 0.22), Color(red: 0.62, green: 0.45, blue: 0.28)]
        }
    }
}

enum AmbientGroup: String, CaseIterable, Identifiable {
    case nature
    case places

    var id: String { rawValue }
}

enum SoundSource: Codable, Hashable {
    case noise(NoiseKind)
    case ambient(AmbientKind)
    case unavailable(String)

    var title: String {
        switch self {
        case .noise(let kind): kind.displayName
        case .ambient(let kind): kind.name
        case .unavailable: AppLocalization.string("Unavailable sound")
        }
    }

    var symbol: String {
        switch self {
        case .noise(let kind): kind.symbol
        case .ambient(let kind): kind.symbol
        case .unavailable: "exclamationmark.triangle"
        }
    }

    var isPro: Bool {
        switch self {
        case .noise(let kind): kind.isPro
        case .ambient(let kind): kind.isPro
        case .unavailable: false
        }
    }

    var sourceIdentifier: String {
        switch self {
        case .noise(let kind): "noise.\(kind.rawValue)"
        case .ambient(let kind): "ambient.\(kind.rawValue)"
        case .unavailable(let identifier): identifier
        }
    }

    var isUnavailable: Bool {
        if case .unavailable = self { return true }
        return false
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case id
    }

    private enum SourceKind: String, Codable {
        case noise
        case ambient
        case unavailable
    }

    private enum LegacySource: Codable {
        case noise(NoiseKind)
        case ambient(AmbientKind)
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self),
           container.contains(.kind) {
            let kind = try container.decode(SourceKind.self, forKey: .kind)
            let identifier = try container.decode(String.self, forKey: .id)
            switch kind {
            case .noise:
                self = NoiseKind(rawValue: identifier).map(Self.noise)
                    ?? .unavailable("noise.\(identifier)")
            case .ambient:
                self = AmbientKind(rawValue: identifier).map(Self.ambient)
                    ?? .unavailable("ambient.\(identifier)")
            case .unavailable:
                self = .unavailable(identifier)
            }
            return
        }

        switch try LegacySource(from: decoder) {
        case .noise(let kind): self = .noise(kind)
        case .ambient(let kind): self = .ambient(kind)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .noise(let kind):
            try container.encode(SourceKind.noise, forKey: .kind)
            try container.encode(kind.rawValue, forKey: .id)
        case .ambient(let kind):
            try container.encode(SourceKind.ambient, forKey: .kind)
            try container.encode(kind.rawValue, forKey: .id)
        case .unavailable(let identifier):
            try container.encode(SourceKind.unavailable, forKey: .kind)
            try container.encode(identifier, forKey: .id)
        }
    }
}

struct SoundLayer: Identifiable, Codable, Hashable {
    var id: UUID
    var source: SoundSource
    var volume: Double
    var tone: Double
    var warmth: Double
    var width: Double
    var isMuted: Bool

    var isAudible: Bool { !isMuted && volume > 0 && !source.isUnavailable }

    init(
        id: UUID = UUID(),
        source: SoundSource,
        volume: Double = 0.72,
        tone: Double = 0.5,
        warmth: Double = 0.5,
        width: Double = 0.5,
        isMuted: Bool = false
    ) {
        self.id = id
        self.source = source
        self.volume = volume
        self.tone = tone
        self.warmth = warmth
        self.width = width
        self.isMuted = isMuted
    }

    static func calibrated(
        id: UUID = UUID(),
        source: SoundSource,
        volumeScale: Double = 1,
        isMuted: Bool = false
    ) -> SoundLayer {
        switch source {
        case .noise(let kind):
            return SoundLayer(
                id: id,
                source: source,
                volume: min(1, kind.mixVolume * volumeScale),
                tone: kind.defaultTone,
                warmth: kind.defaultWarmth,
                width: kind.defaultWidth,
                isMuted: isMuted
            )
        case .ambient(let kind):
            return SoundLayer(
                id: id,
                source: source,
                volume: min(1, kind.mixVolume * volumeScale),
                tone: kind.defaultTone,
                warmth: kind.defaultWarmth,
                width: 0.74,
                isMuted: isMuted
            )
        case .unavailable:
            return SoundLayer(id: id, source: source, volume: 0, isMuted: true)
        }
    }

    mutating func replaceSourceWithCalibration(_ source: SoundSource) {
        self = .calibrated(id: id, source: source, isMuted: isMuted)
    }

    private enum CodingKeys: String, CodingKey {
        case id, source, volume, tone, warmth, width, isMuted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        source = try container.decode(SoundSource.self, forKey: .source)
        volume = try container.decode(Double.self, forKey: .volume)
        tone = try container.decode(Double.self, forKey: .tone)
        warmth = try container.decode(Double.self, forKey: .warmth)
        width = try container.decode(Double.self, forKey: .width)
        isMuted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
    }
}

enum SoundSceneSafety {
    static func maximumLayerCount(isPro: Bool) -> Int { isPro ? 3 : 2 }

    static func accessibleLayers(_ layers: [SoundLayer], isPro: Bool) -> [SoundLayer] {
        let normalized = normalizedLayers(layers)
        guard !isPro else { return normalized }
        return normalized.prefix(maximumLayerCount(isPro: false)).map { original in
            var layer = original
            switch layer.source {
            case .noise(let kind) where kind.isPro:
                layer.replaceSourceWithCalibration(.noise(.pink))
            case .ambient(let kind) where kind.isPro:
                layer.replaceSourceWithCalibration(.ambient(.rain))
            default:
                return original
            }
            // A background entitlement refresh must never turn up a quiet
            // layer. Explicit sound selection still uses its full calibration.
            layer.volume = min(original.volume, layer.volume)
            return layer
        }
    }

    static func normalizedLayers(_ layers: [SoundLayer]) -> [SoundLayer] {
        var usedIDs = Set<UUID>()
        return layers.prefix(3).map { original in
            var layer = original
            if !usedIDs.insert(layer.id).inserted {
                repeat { layer.id = UUID() } while !usedIDs.insert(layer.id).inserted
            }
            layer.volume = normalized(layer.volume, fallback: 0.2, range: 0...1)
            layer.tone = normalized(layer.tone, fallback: 0.5, range: 0...1)
            layer.warmth = normalized(layer.warmth, fallback: 0.5, range: 0...1)
            layer.width = normalized(layer.width, fallback: 0.5, range: 0...1)
            return layer
        }
    }

    static let masterVolumeRange = 0.01...1.0

    static func normalizedMasterVolume(_ value: Double) -> Double {
        normalized(value, fallback: 0.78, range: masterVolumeRange)
    }

    private static func normalized(
        _ value: Double,
        fallback: Double,
        range: ClosedRange<Double>
    ) -> Double {
        guard value.isFinite else { return fallback }
        return min(range.upperBound, max(range.lowerBound, value))
    }
}

struct SoundSceneSnapshot: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var layers: [SoundLayer]
    var masterVolume: Double = 0.78
    var updatedAt: Date

    var requiresPro: Bool {
        layers.count > 2 || layers.contains { $0.source.isPro }
    }
}

enum DriftTab: Hashable {
    case listen
    case sounds
    case saved
    case settings
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: AppLocalization.string("System")
        case .light: AppLocalization.string("Light")
        case .dark: AppLocalization.string("Dark")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case german = "de"
    case spanish = "es"
    case french = "fr"
    case japanese = "ja"
    case korean = "ko"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"

    var id: String { rawValue }

    var locale: Locale {
        locale(preserving: .autoupdatingCurrent)
    }

    func locale(preserving systemLocale: Locale) -> Locale {
        guard self != .system else { return systemLocale }
        // A language choice should preserve the region and the user's 12/24-hour setting.
        var components = Locale.Components(locale: systemLocale)
        components.languageComponents = .init(identifier: rawValue)
        components.languageComponents.region = systemLocale.region
        components.hourCycle = systemLocale.hourCycle
        return Locale(components: components)
    }

    var bundleLocalization: String? {
        self == .system ? nil : rawValue
    }

    func shortTime(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    }

    var title: String {
        switch self {
        case .system: AppLocalization.string("System")
        case .english: AppLocalization.string("English")
        case .german: AppLocalization.string("German")
        case .spanish: AppLocalization.string("Spanish")
        case .french: AppLocalization.string("French")
        case .japanese: AppLocalization.string("Japanese")
        case .korean: AppLocalization.string("Korean")
        case .simplifiedChinese: AppLocalization.string("Simplified Chinese")
        case .traditionalChinese: AppLocalization.string("Traditional Chinese")
        }
    }

    // Keep each option recognizable even if the current language is unfamiliar.
    var menuTitle: String {
        guard self != .system, let name = locale.localizedString(forIdentifier: rawValue) else { return title }
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }
}

enum AppLocalization {
    static var language: AppLanguage {
        let rawValue = UserDefaults.standard.string(forKey: "drift.language") ?? AppLanguage.system.rawValue
        return AppLanguage(rawValue: rawValue) ?? .system
    }

    static func string(_ key: String) -> String {
        guard let localization = language.bundleLocalization else {
            return Bundle.main.localizedString(forKey: key, value: key, table: nil)
        }
        guard let path = Bundle.main.path(forResource: localization, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            assertionFailure("Missing \(localization).lproj in the application bundle")
            return key
        }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
}

enum ListeningIntent: String, CaseIterable, Identifiable, Hashable {
    case sleep
    case focus
    case travel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sleep: AppLocalization.string("Sleep")
        case .focus: AppLocalization.string("Focus")
        case .travel: AppLocalization.string("Travel")
        }
    }

    var symbol: String {
        switch self {
        case .sleep: "moon.stars"
        case .focus: "scope"
        case .travel: "airplane"
        }
    }
}
