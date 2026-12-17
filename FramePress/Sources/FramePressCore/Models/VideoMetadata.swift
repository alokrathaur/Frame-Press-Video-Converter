import Foundation

public struct AudioStreamInfo: Codable, Sendable, Hashable, Identifiable {
    public let index: Int
    public let codecName: String
    public let codecLongName: String?
    public let channels: Int
    public let channelLayout: String?
    public let sampleRate: Int
    public let bitrate: Int64?
    public let language: String?
    public let title: String?

    public var id: Int { index }

    public var displaySummary: String {
        var parts = [codecName.uppercased()]
        if channels > 0 {
            if let layout = channelLayout, !layout.isEmpty {
                parts.append("\(channels)ch (\(layout))")
            } else {
                parts.append("\(channels)ch")
            }
        }
        if sampleRate > 0 {
            parts.append("\(sampleRate / 1000) kHz")
        }
        if let lang = language, !lang.isEmpty, lang != "und" {
            parts.append(lang.uppercased())
        }
        return parts.joined(separator: " • ")
    }

    public init(
        index: Int,
        codecName: String,
        codecLongName: String? = nil,
        channels: Int,
        channelLayout: String? = nil,
        sampleRate: Int,
        bitrate: Int64? = nil,
        language: String? = nil,
        title: String? = nil
    ) {
        self.index = index
        self.codecName = codecName
        self.codecLongName = codecLongName
        self.channels = channels
        self.channelLayout = channelLayout
        self.sampleRate = sampleRate
        self.bitrate = bitrate
        self.language = language
        self.title = title
    }
}

public struct SubtitleStreamInfo: Codable, Sendable, Hashable, Identifiable {
    public let index: Int
    public let codecName: String
    public let codecLongName: String?
    public let language: String?
    public let title: String?
    public let isForced: Bool

    public var id: Int { index }

    public var displaySummary: String {
        var parts = [codecName.uppercased()]
        if let lang = language, !lang.isEmpty, lang != "und" {
            parts.append(lang.uppercased())
        }
        if let title = title, !title.isEmpty {
            parts.append(title)
        }
        if isForced {
            parts.append("Forced")
        }
        return parts.joined(separator: " • ")
    }

    public init(
        index: Int,
        codecName: String,
        codecLongName: String? = nil,
        language: String? = nil,
        title: String? = nil,
        isForced: Bool = false
    ) {
        self.index = index
        self.codecName = codecName
        self.codecLongName = codecLongName
        self.language = language
        self.title = title
        self.isForced = isForced
    }
}

public struct VideoMetadata: Codable, Sendable, Hashable {
    public let fileName: String
    public let filePath: String
    public let fileSize: Int64
    public let formatName: String
    public let formatLongName: String
    public let duration: TimeInterval
    public let videoCodec: String
    public let videoCodecLongName: String?
    public let pixelFormat: String?
    public let colorSpace: String?
    public let codedWidth: Int
    public let codedHeight: Int
    public let rotation: Int
    public let frameRate: Double
    public let frameRateDisplay: String
    public let isVariableFrameRate: Bool
    public let overallBitrate: Int64
    public let videoBitrate: Int64?
    public let sampleAspectRatio: String?
    public let displayAspectRatio: String?
    public let audioStreams: [AudioStreamInfo]
    public let subtitleStreams: [SubtitleStreamInfo]
    public let metadataTags: [String: String]

    public var displayWidth: Int {
        abs(rotation) == 90 || abs(rotation) == 270 ? codedHeight : codedWidth
    }

    public var displayHeight: Int {
        abs(rotation) == 90 || abs(rotation) == 270 ? codedWidth : codedHeight
    }

    public var hasAudio: Bool { !audioStreams.isEmpty }
    public var hasSubtitles: Bool { !subtitleStreams.isEmpty }
    public var primaryAudioCodec: String? { audioStreams.first?.codecName }
    public var primaryAudioChannels: Int? { audioStreams.first?.channels }
    public var primaryAudioSampleRate: Int? { audioStreams.first?.sampleRate }

    public var effectiveVideoBitrate: Int64 {
        if let videoBitrate, videoBitrate > 0 {
            return videoBitrate
        }
        if overallBitrate > 0 {
            let audioTotal = audioStreams.compactMap(\.bitrate).reduce(0, +)
            return max(overallBitrate - audioTotal, overallBitrate * 85 / 100)
        }
        if duration > 0 && fileSize > 0 {
            return Int64(Double(fileSize * 8) / duration * 0.88)
        }
        return 5_000_000
    }

    public var computedAspectRatio: Double {
        guard displayHeight > 0 else { return 16.0 / 9.0 }
        return Double(displayWidth) / Double(displayHeight)
    }

    public var aspectRatioDisplay: String {
        if let dar = displayAspectRatio, !dar.isEmpty, dar != "0:1", dar != "N/A", abs(rotation) != 90 && abs(rotation) != 270 {
            return dar
        }
        guard displayWidth > 0 && displayHeight > 0 else { return "Unknown" }
        let divisor = gcd(displayWidth, displayHeight)
        let w = displayWidth / divisor
        let h = displayHeight / divisor
        if w <= 40 && h <= 40 {
            return "\(w):\(h)"
        }
        return String(format: "%.2f:1", computedAspectRatio)
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    public var formattedDuration: String {
        TimeFormatting.formatDuration(duration)
    }

    public var formattedResolution: String {
        "\(displayWidth) × \(displayHeight)"
    }

    public var formattedBitrate: String {
        let bps = overallBitrate > 0 ? overallBitrate : effectiveVideoBitrate
        if bps >= 1_000_000 {
            return String(format: "%.2f Mbps", Double(bps) / 1_000_000.0)
        } else if bps >= 1_000 {
            return String(format: "%.0f kbps", Double(bps) / 1_000.0)
        }
        return "\(bps) bps"
    }

    public var containerDisplayName: String {
        let ext = URL(fileURLWithPath: filePath).pathExtension.uppercased()
        return ext.isEmpty ? formatName.uppercased() : ext
    }

    public init(
        fileName: String,
        filePath: String,
        fileSize: Int64,
        formatName: String,
        formatLongName: String,
        duration: TimeInterval,
        videoCodec: String,
        videoCodecLongName: String? = nil,
        pixelFormat: String? = nil,
        colorSpace: String? = nil,
        codedWidth: Int,
        codedHeight: Int,
        rotation: Int = 0,
        frameRate: Double,
        frameRateDisplay: String,
        isVariableFrameRate: Bool = false,
        overallBitrate: Int64,
        videoBitrate: Int64? = nil,
        sampleAspectRatio: String? = nil,
        displayAspectRatio: String? = nil,
        audioStreams: [AudioStreamInfo] = [],
        subtitleStreams: [SubtitleStreamInfo] = [],
        metadataTags: [String: String] = [:]
    ) {
        self.fileName = fileName
        self.filePath = filePath
        self.fileSize = fileSize
        self.formatName = formatName
        self.formatLongName = formatLongName
        self.duration = duration
        self.videoCodec = videoCodec
        self.videoCodecLongName = videoCodecLongName
        self.pixelFormat = pixelFormat
        self.colorSpace = colorSpace
        self.codedWidth = codedWidth
        self.codedHeight = codedHeight
        self.rotation = rotation
        self.frameRate = frameRate
        self.frameRateDisplay = frameRateDisplay
        self.isVariableFrameRate = isVariableFrameRate
        self.overallBitrate = overallBitrate
        self.videoBitrate = videoBitrate
        self.sampleAspectRatio = sampleAspectRatio
        self.displayAspectRatio = displayAspectRatio
        self.audioStreams = audioStreams
        self.subtitleStreams = subtitleStreams
        self.metadataTags = metadataTags
    }

    private func gcd(_ a: Int, _ b: Int) -> Int {
        var x = abs(a)
        var y = abs(b)
        while y != 0 {
            let t = x % y
            x = y
            y = t
        }
        return max(x, 1)
    }
}

public enum TimeFormatting {
    public static func formatDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let totalSeconds = Int(seconds.rounded(.down))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func formatTimecode(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00.0" }
        let hours = Int(seconds) / 3600
        let minutes = (Int(seconds) % 3600) / 60
        let secs = seconds.truncatingRemainder(dividingBy: 60)
        if hours > 0 {
            return String(format: "%d:%02d:%04.1f", hours, minutes, secs)
        }
        return String(format: "%02d:%04.1f", minutes, secs)
    }
}
