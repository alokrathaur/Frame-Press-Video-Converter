import Foundation
import SwiftUI

public enum NavigationSection: String, CaseIterable, Identifiable, Sendable {
    case compress = "Compress"
    case convert = "Convert"
    case resizeCrop = "Resize & Crop"
    case batch = "Batch Processing"
    case history = "History"
    case settings = "Settings"

    public var id: String { rawValue }

    public var iconName: String {
        switch self {
        case .compress: return "arrow.down.right.and.arrow.up.left"
        case .convert: return "arrow.triangle.2.circlepath"
        case .resizeCrop: return "crop"
        case .batch: return "square.stack.3d.up"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        }
    }

    public var subtitle: String {
        switch self {
        case .compress: return "Shrink file size while preserving visual clarity"
        case .convert: return "Remux or transcode across containers & codecs"
        case .resizeCrop: return "Reframe aspect ratios, crop, pad, or scale"
        case .batch: return "Queue multiple videos or folders locally"
        case .history: return "Review past exports and repeat configurations"
        case .settings: return "Defaults, Apple Silicon acceleration & FFmpeg"
        }
    }
}

public enum CompressionPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case maximumQuality = "Maximum Quality"
    case highQuality = "High Quality"
    case balanced = "Balanced"
    case smallerFile = "Smaller File"
    case extremeCompression = "Extreme Compression"
    case custom = "Custom"

    public var id: String { rawValue }

    public var description: String {
        switch self {
        case .maximumQuality: return "Virtually lossless visual fidelity"
        case .highQuality: return "Crisp detail with strong size reduction"
        case .balanced: return "Best quality-to-size sweet spot"
        case .smallerFile: return "Noticeably smaller files for sharing"
        case .extremeCompression: return "Smallest footprint, softer fine detail"
        case .custom: return "Manual CRF or target file size control"
        }
    }

    public func defaultCRF(for codec: VideoCodecOption) -> Int {
        switch codec {
        case .h264:
            switch self {
            case .maximumQuality: return 18
            case .highQuality: return 20
            case .balanced: return 23
            case .smallerFile: return 26
            case .extremeCompression: return 30
            case .custom: return 23
            }
        case .h265:
            switch self {
            case .maximumQuality: return 20
            case .highQuality: return 23
            case .balanced: return 26
            case .smallerFile: return 29
            case .extremeCompression: return 32
            case .custom: return 26
            }
        case .av1:
            switch self {
            case .maximumQuality: return 24
            case .highQuality: return 28
            case .balanced: return 32
            case .smallerFile: return 36
            case .extremeCompression: return 42
            case .custom: return 32
            }
        case .vp9:
            switch self {
            case .maximumQuality: return 24
            case .highQuality: return 28
            case .balanced: return 32
            case .smallerFile: return 36
            case .extremeCompression: return 40
            case .custom: return 32
            }
        case .prores, .copy:
            return 23
        }
    }

    /// Maps CRF-like quality intent to VideoToolbox quality (0-100, higher = better)
    public var videoToolboxQuality: Int {
        switch self {
        case .maximumQuality: return 80
        case .highQuality: return 70
        case .balanced: return 60
        case .smallerFile: return 48
        case .extremeCompression: return 36
        case .custom: return 60
        }
    }
}

public enum VideoCodecOption: String, CaseIterable, Identifiable, Codable, Sendable {
    case h265 = "H.265 / HEVC"
    case h264 = "H.264"
    case av1 = "AV1"
    case prores = "ProRes"
    case vp9 = "VP9"
    case copy = "Stream Copy"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .h265: return "HEVC"
        case .h264: return "H.264"
        case .av1: return "AV1"
        case .prores: return "ProRes"
        case .vp9: return "VP9"
        case .copy: return "Copy"
        }
    }

    public var supportsCRF: Bool {
        switch self {
        case .h264, .h265, .av1, .vp9: return true
        case .prores, .copy: return false
        }
    }

    public var supportsHardwareAcceleration: Bool {
        switch self {
        case .h264, .h265, .prores: return true
        case .av1, .vp9, .copy: return false
        }
    }

    public func isCompatible(with container: OutputContainer) -> Bool {
        switch (self, container) {
        case (.copy, _): return true
        case (.h264, .mp4), (.h264, .mov), (.h264, .mkv): return true
        case (.h265, .mp4), (.h265, .mov), (.h265, .mkv): return true
        case (.av1, .mp4), (.av1, .mkv), (.av1, .webm): return true
        case (.vp9, .webm), (.vp9, .mkv), (.vp9, .mp4): return true
        case (.prores, .mov), (.prores, .mkv): return true
        default: return false
        }
    }

    public var crfRange: ClosedRange<Int> {
        switch self {
        case .h264: return 14...40
        case .h265: return 16...42
        case .av1: return 18...52
        case .vp9: return 18...52
        case .prores, .copy: return 0...51
        }
    }
}

public enum ProcessingMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case maximumQuality = "Maximum Quality (Software)"
    case fasterEncoding = "Faster Encoding (Apple Silicon)"

    public var id: String { rawValue }

    public var explanation: String {
        switch self {
        case .maximumQuality:
            return "Uses CPU encoders (libx264/libx265/SVT-AV1) for superior compression efficiency and smaller files at equal visual quality."
        case .fasterEncoding:
            return "Uses Apple Silicon VideoToolbox hardware acceleration for dramatically faster encoding. File sizes and quality behavior differ from CRF software mode."
        }
    }
}

public enum EncoderSpeed: String, CaseIterable, Identifiable, Codable, Sendable {
    case ultrafast, veryfast, fast, medium, slow, slower

    public var id: String { rawValue }
    public var displayName: String { rawValue.capitalized }

    /// SVT-AV1 preset index (0 = slowest, 13 = fastest)
    public var svtAv1Preset: Int {
        switch self {
        case .ultrafast: return 10
        case .veryfast: return 8
        case .fast: return 7
        case .medium: return 6
        case .slow: return 4
        case .slower: return 3
        }
    }
}

public enum OutputContainer: String, CaseIterable, Identifiable, Codable, Sendable {
    case mp4 = "MP4"
    case mov = "MOV"
    case mkv = "MKV"
    case webm = "WEBM"

    public var id: String { rawValue }
    public var fileExtension: String { rawValue.lowercased() }

    public var supportedVideoCodecs: [VideoCodecOption] {
        VideoCodecOption.allCases.filter { $0.isCompatible(with: self) }
    }

    public var defaultAudioCodec: AudioCodecOption {
        switch self {
        case .mp4, .mov: return .aac
        case .mkv: return .aac
        case .webm: return .opus
        }
    }

    public var supportedAudioCodecs: [AudioCodecOption] {
        switch self {
        case .mp4: return [.copy, .aac, .mp3, .alac, .none]
        case .mov: return [.copy, .aac, .alac, .mp3, .none]
        case .mkv: return [.copy, .aac, .opus, .flac, .mp3, .alac, .none]
        case .webm: return [.copy, .opus, .none]
        }
    }
}

public enum AudioCodecOption: String, CaseIterable, Identifiable, Codable, Sendable {
    case copy = "Copy Original"
    case aac = "AAC"
    case opus = "Opus"
    case mp3 = "MP3"
    case alac = "ALAC (Lossless)"
    case flac = "FLAC (Lossless)"
    case none = "Remove Audio"

    public var id: String { rawValue }

    public var ffmpegCodecName: String? {
        switch self {
        case .copy: return "copy"
        case .aac: return "aac"
        case .opus: return "libopus"
        case .mp3: return "libmp3lame"
        case .alac: return "alac"
        case .flac: return "flac"
        case .none: return nil
        }
    }

    public var usesBitrate: Bool {
        switch self {
        case .aac, .opus, .mp3: return true
        case .copy, .alac, .flac, .none: return false
        }
    }
}

public enum ProResProfile: String, CaseIterable, Identifiable, Codable, Sendable {
    case proxy = "Proxy"
    case lt = "LT"
    case standard = "422"
    case hq = "422 HQ"

    public var id: String { rawValue }
    public var ffmpegProfileIndex: Int {
        switch self {
        case .proxy: return 0
        case .lt: return 1
        case .standard: return 2
        case .hq: return 3
        }
    }
}

public enum AspectRatioPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case original = "Original"
    case ratio16x9 = "16:9"
    case ratio9x16 = "9:16"
    case ratio1x1 = "1:1"
    case ratio4x5 = "4:5"
    case ratio5x4 = "5:4"
    case ratio4x3 = "4:3"
    case ratio3x4 = "3:4"
    case ratio21x9 = "21:9"
    case ratio239x1 = "2.39:1"
    case custom = "Custom"

    public var id: String { rawValue }

    public var numericRatio: Double? {
        switch self {
        case .original, .custom: return nil
        case .ratio16x9: return 16.0 / 9.0
        case .ratio9x16: return 9.0 / 16.0
        case .ratio1x1: return 1.0
        case .ratio4x5: return 4.0 / 5.0
        case .ratio5x4: return 5.0 / 4.0
        case .ratio4x3: return 4.0 / 3.0
        case .ratio3x4: return 3.0 / 4.0
        case .ratio21x9: return 21.0 / 9.0
        case .ratio239x1: return 2.39
        }
    }

    public var resolutionPresets: [ResolutionPreset] {
        switch self {
        case .ratio16x9:
            return [
                ResolutionPreset(width: 3840, height: 2160, label: "3840 × 2160 (4K)"),
                ResolutionPreset(width: 2560, height: 1440, label: "2560 × 1440 (1440p)"),
                ResolutionPreset(width: 1920, height: 1080, label: "1920 × 1080 (1080p)"),
                ResolutionPreset(width: 1280, height: 720, label: "1280 × 720 (720p)"),
                ResolutionPreset(width: 854, height: 480, label: "854 × 480 (480p)")
            ]
        case .ratio9x16:
            return [
                ResolutionPreset(width: 2160, height: 3840, label: "2160 × 3840 (4K Vertical)"),
                ResolutionPreset(width: 1440, height: 2560, label: "1440 × 2560 (1440p Vertical)"),
                ResolutionPreset(width: 1080, height: 1920, label: "1080 × 1920 (Reels/Shorts)"),
                ResolutionPreset(width: 720, height: 1280, label: "720 × 1280"),
                ResolutionPreset(width: 480, height: 854, label: "480 × 854")
            ]
        case .ratio1x1:
            return [
                ResolutionPreset(width: 1080, height: 1080, label: "1080 × 1080"),
                ResolutionPreset(width: 720, height: 720, label: "720 × 720")
            ]
        case .ratio4x5:
            return [
                ResolutionPreset(width: 1080, height: 1350, label: "1080 × 1350"),
                ResolutionPreset(width: 720, height: 900, label: "720 × 900")
            ]
        case .ratio5x4:
            return [
                ResolutionPreset(width: 1350, height: 1080, label: "1350 × 1080"),
                ResolutionPreset(width: 900, height: 720, label: "900 × 720")
            ]
        case .ratio4x3:
            return [
                ResolutionPreset(width: 1440, height: 1080, label: "1440 × 1080"),
                ResolutionPreset(width: 960, height: 720, label: "960 × 720")
            ]
        case .ratio3x4:
            return [
                ResolutionPreset(width: 1080, height: 1440, label: "1080 × 1440"),
                ResolutionPreset(width: 720, height: 960, label: "720 × 960")
            ]
        case .ratio21x9:
            return [
                ResolutionPreset(width: 2560, height: 1080, label: "2560 × 1080"),
                ResolutionPreset(width: 3440, height: 1440, label: "3440 × 1440")
            ]
        case .ratio239x1:
            return [
                ResolutionPreset(width: 1920, height: 804, label: "1920 × 804 (Scope)"),
                ResolutionPreset(width: 3840, height: 1606, label: "3840 × 1606 (4K Scope)")
            ]
        case .original, .custom:
            return []
        }
    }
}

public struct ResolutionPreset: Identifiable, Hashable, Codable, Sendable {
    public let width: Int
    public let height: Int
    public let label: String

    public var id: String { "\(width)x\(height)" }
}

public enum AspectTransformMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case cropToFill = "Crop to Fill"
    case fitWithPadding = "Fit with Padding"
    case stretch = "Stretch"

    public var id: String { rawValue }

    public var description: String {
        switch self {
        case .cropToFill: return "Fill target frame completely by trimming overflow."
        case .fitWithPadding: return "Keep the entire video visible with letterbox or blur padding."
        case .stretch: return "Stretch image to fit target dimensions (may distort proportions)."
        }
    }
}

public enum PaddingStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case black = "Black"
    case blurred = "Blurred Video"
    case customColor = "Custom Color"

    public var id: String { rawValue }
}

public enum FrameRateOption: String, CaseIterable, Identifiable, Codable, Sendable {
    case original = "Original"
    case fps24 = "24 fps"
    case fps25 = "25 fps"
    case fps30 = "30 fps"
    case fps50 = "50 fps"
    case fps60 = "60 fps"

    public var id: String { rawValue }

    public var numericValue: Double? {
        switch self {
        case .original: return nil
        case .fps24: return 24
        case .fps25: return 25
        case .fps30: return 30
        case .fps50: return 50
        case .fps60: return 60
        }
    }
}

public struct RGBColor: Codable, Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double = 0.05, green: Double = 0.06, blue: Double = 0.09) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var ffmpegHex: String {
        let r = Int((min(max(red, 0), 1) * 255).rounded())
        let g = Int((min(max(green, 0), 1) * 255).rounded())
        let b = Int((min(max(blue, 0), 1) * 255).rounded())
        return String(format: "0x%02X%02X%02X", r, g, b)
    }

    public var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }
}

public struct CompressionSettings: Codable, Equatable, Sendable {
    // Codec & Container
    public var container: OutputContainer = .mp4
    public var videoCodec: VideoCodecOption = .h265
    public var processingMode: ProcessingMode = .maximumQuality
    public var preset: CompressionPreset = .balanced
    public var customCRF: Int = 26
    public var encoderSpeed: EncoderSpeed = .medium
    public var proresProfile: ProResProfile = .standard

    // Target Size Mode
    public var useTargetFileSize: Bool = false
    public var targetFileSizeMB: Double = 50.0
    public var videoBitrateKbps: Int? = nil

    // Resolution & Aspect Ratio
    public var preserveOriginalResolution: Bool = true
    public var aspectRatioPreset: AspectRatioPreset = .original
    public var targetWidth: Int = 1920
    public var targetHeight: Int = 1080
    public var transformMode: AspectTransformMode = .cropToFill
    public var paddingStyle: PaddingStyle = .black
    public var paddingColor: RGBColor = RGBColor()
    /// Normalized crop anchor (-1.0 = left/top, 0.0 = center, +1.0 = right/bottom)
    public var cropOffsetX: Double = 0.0
    public var cropOffsetY: Double = 0.0
    public var useSmartSubjectCrop: Bool = false

    // Frame rate
    public var frameRate: FrameRateOption = .original

    // Audio
    public var audioCodec: AudioCodecOption = .aac
    public var audioBitrateKbps: Int = 128

    // Metadata & Subtitles
    public var preserveMetadata: Bool = true
    public var preserveSubtitles: Bool = true

    // Trimming (optional)
    public var trimEnabled: Bool = false
    public var trimStartSeconds: Double = 0.0
    public var trimEndSeconds: Double? = nil

    // Expert Mode
    public var expertModeEnabled: Bool = false
    public var customFFmpegArguments: String = ""

    public init() {}

    public var effectiveCRF: Int {
        if preset == .custom {
            return customCRF
        }
        return preset.defaultCRF(for: videoCodec)
    }

    public var hasTransformFilters: Bool {
        !preserveOriginalResolution || aspectRatioPreset != .original
    }

    public func resolvedDimensions(for source: VideoMetadata) -> (width: Int, height: Int) {
        let srcW = max(source.displayWidth, 2)
        let srcH = max(source.displayHeight, 2)

        if preserveOriginalResolution && aspectRatioPreset == .original {
            return (evenDimension(srcW), evenDimension(srcH))
        }

        if !preserveOriginalResolution && aspectRatioPreset == .original {
            let w = max(targetWidth, 16)
            let h = max(targetHeight, 16)
            return (evenDimension(w), evenDimension(h))
        }

        if aspectRatioPreset == .custom || !preserveOriginalResolution {
            return (evenDimension(max(targetWidth, 16)), evenDimension(max(targetHeight, 16)))
        }

        // Aspect ratio changed while preserveOriginalResolution is true:
        // Pick crisp default matching source scale
        if let ratio = aspectRatioPreset.numericRatio {
            if ratio >= 1.0 {
                let h = min(srcH, 1080)
                let w = Int((Double(h) * ratio).rounded())
                return (evenDimension(max(w, 16)), evenDimension(max(h, 16)))
            } else {
                let w = min(srcW, 1080)
                let h = Int((Double(w) / ratio).rounded())
                return (evenDimension(max(w, 16)), evenDimension(max(h, 16)))
            }
        }
        return (evenDimension(srcW), evenDimension(srcH))
    }

    public func effectiveDuration(for source: VideoMetadata) -> TimeInterval {
        guard trimEnabled else { return max(source.duration, 0.1) }
        let start = max(0, trimStartSeconds)
        let end = min(source.duration, trimEndSeconds ?? source.duration)
        return max(end - start, 0.1)
    }

    public var summaryDescription: String {
        if videoCodec == .copy {
            return "Stream Copy → \(container.rawValue)"
        }
        var parts = [videoCodec.shortLabel, container.rawValue]
        if useTargetFileSize {
            parts.append("Target \(Int(targetFileSizeMB.rounded())) MB")
        } else if videoCodec.supportsCRF && processingMode == .maximumQuality {
            parts.append("CRF \(effectiveCRF)")
        } else if processingMode == .fasterEncoding && videoCodec.supportsHardwareAcceleration {
            parts.append("VideoToolbox")
        }
        if !preserveOriginalResolution || aspectRatioPreset != .original {
            parts.append(aspectRatioPreset == .original ? "\(targetWidth)×\(targetHeight)" : aspectRatioPreset.rawValue)
        }
        return parts.joined(separator: " • ")
    }

    private func evenDimension(_ value: Int) -> Int {
        let clamped = max(value, 2)
        return clamped % 2 == 0 ? clamped : clamped + 1
    }
}
