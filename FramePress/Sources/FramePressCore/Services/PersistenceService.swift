import Foundation

public enum AppAppearancePreference: String, CaseIterable, Identifiable, Codable, Sendable {
    case dark = "Dark (Recommended)"
    case system = "System"
    case light = "Light"

    public var id: String { rawValue }
}

public struct AppPreferences: Codable, Equatable, Sendable {
    public var defaultContainer: OutputContainer = .mp4
    public var defaultVideoCodec: VideoCodecOption = .h265
    public var defaultPreset: CompressionPreset = .balanced
    public var defaultProcessingMode: ProcessingMode = .maximumQuality
    public var defaultAspectRatio: AspectRatioPreset = .original
    public var defaultAudioCodec: AudioCodecOption = .aac
    public var defaultAudioBitrateKbps: Int = 128
    public var preserveMetadata: Bool = true
    public var preserveSubtitles: Bool = true
    public var maxConcurrentJobs: Int = 1
    public var appearance: AppAppearancePreference = .dark
    public var exportSettings: ExportSettings = ExportSettings()

    public init() {}

    public func makeInitialCompressionSettings() -> CompressionSettings {
        var s = CompressionSettings()
        s.container = defaultContainer
        s.videoCodec = defaultVideoCodec
        s.preset = defaultPreset
        s.customCRF = defaultPreset.defaultCRF(for: defaultVideoCodec)
        s.processingMode = defaultProcessingMode
        s.aspectRatioPreset = defaultAspectRatio
        s.preserveOriginalResolution = (defaultAspectRatio == .original)
        s.audioCodec = defaultAudioCodec
        s.audioBitrateKbps = defaultAudioBitrateKbps
        s.preserveMetadata = preserveMetadata
        s.preserveSubtitles = preserveSubtitles
        return s
    }
}

public final class PersistenceService: Sendable {
    private let defaultsKeyPreferences = "com.framepress.preferences.v1"
    private let defaultsKeyRecents = "com.framepress.recentFiles.v1"
    private let historyURL: URL

    public init(storageDirectory: URL = FileManagerService.appSupportDirectory) {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        self.historyURL = storageDirectory.appendingPathComponent("history.json")
    }

    public func loadPreferences() -> AppPreferences {
        guard let data = UserDefaults.standard.data(forKey: defaultsKeyPreferences),
              let prefs = try? JSONDecoder().decode(AppPreferences.self, from: data) else {
            return AppPreferences()
        }
        return prefs
    }

    public func savePreferences(_ preferences: AppPreferences) {
        if let data = try? JSONEncoder().encode(preferences) {
            UserDefaults.standard.set(data, forKey: defaultsKeyPreferences)
        }
    }

    public func loadRecentFilePaths() -> [String] {
        UserDefaults.standard.stringArray(forKey: defaultsKeyRecents) ?? []
    }

    public func saveRecentFilePaths(_ paths: [String]) {
        UserDefaults.standard.set(Array(paths.prefix(12)), forKey: defaultsKeyRecents)
    }

    public func loadHistory() -> [JobHistoryEntry] {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([JobHistoryEntry].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.date > $1.date }
    }

    public func saveHistory(_ entries: [JobHistoryEntry]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(entries) {
            try? data.write(to: historyURL, options: .atomic)
        }
    }
}
