import Foundation

public struct CompressionEstimate: Sendable, Equatable {
    public let originalSizeBytes: Int64
    public let estimatedOutputSizeBytes: Int64
    public let estimatedSavingsBytes: Int64
    public let estimatedCompressionPercentage: Double
    public let targetWidth: Int
    public let targetHeight: Int
    public let recommendedVideoBitrateKbps: Int?
    public let note: String?
    public let isWarning: Bool

    public var formattedOriginalSize: String {
        ByteCountFormatter.string(fromByteCount: originalSizeBytes, countStyle: .file)
    }

    public var formattedEstimatedSize: String {
        ByteCountFormatter.string(fromByteCount: estimatedOutputSizeBytes, countStyle: .file)
    }

    public var formattedEstimatedSavings: String {
        if estimatedSavingsBytes >= 0 {
            return ByteCountFormatter.string(fromByteCount: estimatedSavingsBytes, countStyle: .file)
        } else {
            let extra = ByteCountFormatter.string(fromByteCount: -estimatedSavingsBytes, countStyle: .file)
            return "+\(extra) larger"
        }
    }

    public var formattedResolution: String {
        "\(targetWidth) × \(targetHeight)"
    }
}

public enum CompressionEstimator {
    public static func estimate(for source: VideoMetadata, settings: CompressionSettings) -> CompressionEstimate {
        let dims = settings.resolvedDimensions(for: source)
        let duration = max(settings.effectiveDuration(for: source), 0.1)
        let trimRatio = source.duration > 0 ? min(max(duration / source.duration, 0.01), 1.0) : 1.0
        let effectiveSourceBytes = Int64(Double(source.fileSize) * trimRatio)

        // Stream Copy estimate
        if settings.videoCodec == .copy && !settings.hasTransformFilters && settings.frameRate == .original {
            let estBytes = max(effectiveSourceBytes, 1024)
            let savings = source.fileSize - estBytes
            let pct = source.fileSize > 0 ? (Double(savings) / Double(source.fileSize)) * 100.0 : 0
            return CompressionEstimate(
                originalSizeBytes: source.fileSize,
                estimatedOutputSizeBytes: estBytes,
                estimatedSavingsBytes: savings,
                estimatedCompressionPercentage: pct,
                targetWidth: dims.width,
                targetHeight: dims.height,
                recommendedVideoBitrateKbps: nil,
                note: "Stream copy remuxes without re-encoding video quality.",
                isWarning: false
            )
        }

        // Target File Size Mode
        if settings.useTargetFileSize && settings.videoCodec != .prores {
            let targetBytes = Int64(max(settings.targetFileSizeMB, 0.5) * 1_000_000.0)
            let audioKbps = effectiveAudioKbps(source: source, settings: settings)
            let totalTargetKbps = (Double(targetBytes) * 8.0) / duration / 1000.0
            let overheadFactor = 0.985
            let rawVideoKbps = Int((totalTargetKbps * overheadFactor) - Double(audioKbps))
            let clampedVideoKbps = max(rawVideoKbps, 80)

            let savings = source.fileSize - targetBytes
            let pct = source.fileSize > 0 ? (Double(savings) / Double(source.fileSize)) * 100.0 : 0
            let warning = rawVideoKbps < 150
                ? "Target size is very small for \(TimeFormatting.formatDuration(duration)); expect heavy compression artifacts."
                : nil

            return CompressionEstimate(
                originalSizeBytes: source.fileSize,
                estimatedOutputSizeBytes: targetBytes,
                estimatedSavingsBytes: savings,
                estimatedCompressionPercentage: pct,
                targetWidth: dims.width,
                targetHeight: dims.height,
                recommendedVideoBitrateKbps: clampedVideoKbps,
                note: warning ?? "Estimated bitrate: ~\(clampedVideoKbps) kbps video + \(audioKbps) kbps audio.",
                isWarning: warning != nil
            )
        }

        // ProRes estimate (high bitrate intra-frame editing format)
        if settings.videoCodec == .prores {
            let pixelFactor = Double(dims.width * dims.height) / (1920.0 * 1080.0)
            let fpsFactor = (settings.frameRate.numericValue ?? source.frameRate) / 30.0
            let mbpsAt1080p30: Double
            switch settings.proresProfile {
            case .proxy: mbpsAt1080p30 = 45.0
            case .lt: mbpsAt1080p30 = 102.0
            case .standard: mbpsAt1080p30 = 147.0
            case .hq: mbpsAt1080p30 = 220.0
            }
            let estVideoBytes = Int64((mbpsAt1080p30 * pixelFactor * max(fpsFactor, 0.2) * 1_000_000.0 / 8.0) * duration)
            let audioBytes = Int64(Double(effectiveAudioKbps(source: source, settings: settings) * 1000 / 8) * duration)
            let totalEst = estVideoBytes + audioBytes
            let savings = source.fileSize - totalEst
            let pct = source.fileSize > 0 ? (Double(savings) / Double(source.fileSize)) * 100.0 : 0
            return CompressionEstimate(
                originalSizeBytes: source.fileSize,
                estimatedOutputSizeBytes: totalEst,
                estimatedSavingsBytes: savings,
                estimatedCompressionPercentage: pct,
                targetWidth: dims.width,
                targetHeight: dims.height,
                recommendedVideoBitrateKbps: nil,
                note: "ProRes is an intermediate editing codec designed for scrubbing speed rather than small file size.",
                isWarning: false
            )
        }

        // CRF-based intelligent estimate
        let sourcePixels = max(Double(source.displayWidth * source.displayHeight), 1.0)
        let targetPixels = max(Double(dims.width * dims.height), 1.0)
        let resolutionScale = pow(targetPixels / sourcePixels, 0.82)

        let srcFPS = max(source.frameRate, 1.0)
        let targetFPS = min(settings.frameRate.numericValue ?? srcFPS, srcFPS)
        let fpsScale = pow(targetFPS / srcFPS, 0.7)

        let srcVideoBitrateBps = Double(source.effectiveVideoBitrate)
        let sourceCodecEfficiency = sourceEfficiencyFactor(source.videoCodec)
        let targetCodecEfficiency = targetEfficiencyFactor(settings.videoCodec)

        // Normalize source to H.264 equivalent complexity, then scale to target codec
        let normalizedH264Bps = srcVideoBitrateBps / sourceCodecEfficiency
        let crf = Double(settings.effectiveCRF)
        let referenceCRF = referenceCRFForCodec(settings.videoCodec)
        // Roughly 12% bitrate change per CRF step (standard x264/x265 ~6 steps = 2x bitrate)
        let crfScale = pow(2.0, (referenceCRF - crf) / 6.0)

        let hwScale = (settings.processingMode == .fasterEncoding && settings.videoCodec.supportsHardwareAcceleration) ? 1.16 : 1.0

        // Baseline target bitrate relative to source complexity
        var estVideoBps = normalizedH264Bps * targetCodecEfficiency * resolutionScale * fpsScale * crfScale * hwScale

        // Guard against unrealistic estimates on uncompressed/very high bitrate sources vs already dense sources
        let baselineBppBps = targetPixels * targetFPS * 0.085 * targetCodecEfficiency * crfScale
        if srcVideoBitrateBps > baselineBppBps * 2.5 {
            // High-bitrate source (e.g. camera MOV / ProRes / Screen recording) compresses dramatically
            estVideoBps = min(estVideoBps * 0.65, baselineBppBps * 1.45)
        }

        // Cap CRF estimate so an already-compressed source doesn't unrealistically claim 95% reduction or huge inflation
        estVideoBps = max(estVideoBps, 120_000)

        let audioKbps = effectiveAudioKbps(source: source, settings: settings)
        let estVideoBytes = Int64((estVideoBps / 8.0) * duration)
        let estAudioBytes = Int64((Double(audioKbps) * 1000.0 / 8.0) * duration)
        let containerOverhead = Int64(Double(estVideoBytes + estAudioBytes) * 0.015)
        let totalEstimated = max(estVideoBytes + estAudioBytes + containerOverhead, 8192)

        let savings = source.fileSize - totalEstimated
        let pct = source.fileSize > 0 ? (Double(savings) / Double(source.fileSize)) * 100.0 : 0

        var note: String? = nil
        var isWarning = false
        if totalEstimated > effectiveSourceBytes && settings.preset == .maximumQuality {
            note = "Source is already efficiently compressed; Maximum Quality may not shrink file size."
            isWarning = true
        }

        return CompressionEstimate(
            originalSizeBytes: source.fileSize,
            estimatedOutputSizeBytes: totalEstimated,
            estimatedSavingsBytes: savings,
            estimatedCompressionPercentage: pct,
            targetWidth: dims.width,
            targetHeight: dims.height,
            recommendedVideoBitrateKbps: nil,
            note: note,
            isWarning: isWarning
        )
    }

    private static func effectiveAudioKbps(source: VideoMetadata, settings: CompressionSettings) -> Int {
        guard source.hasAudio, settings.audioCodec != .none else { return 0 }
        if settings.audioCodec == .copy {
            if let br = source.audioStreams.first?.bitrate, br > 0 {
                return Int(br / 1000)
            }
            return 128
        }
        if settings.audioCodec == .alac || settings.audioCodec == .flac {
            return 850
        }
        return settings.audioBitrateKbps
    }

    private static func sourceEfficiencyFactor(_ codec: String) -> Double {
        switch codec.lowercased() {
        case "hevc", "h265": return 0.62
        case "av1": return 0.50
        case "vp9": return 0.65
        case "prores": return 5.5
        case "mpeg4", "msmpeg4v3", "flv1", "wmv3": return 1.35
        default: return 1.0 // h264 & others
        }
    }

    private static func targetEfficiencyFactor(_ codec: VideoCodecOption) -> Double {
        switch codec {
        case .h264: return 0.72
        case .h265: return 0.45
        case .av1: return 0.36
        case .vp9: return 0.48
        case .prores: return 4.5
        case .copy: return 1.0
        }
    }

    private static func referenceCRFForCodec(_ codec: VideoCodecOption) -> Double {
        switch codec {
        case .h264: return 23.0
        case .h265: return 26.0
        case .av1: return 32.0
        case .vp9: return 32.0
        case .prores, .copy: return 23.0
        }
    }
}
