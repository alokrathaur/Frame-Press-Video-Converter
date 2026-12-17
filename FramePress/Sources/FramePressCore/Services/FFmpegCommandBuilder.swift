import Foundation

public struct FFmpegCommandPlan: Sendable, Equatable {
    public let arguments: [String]
    public let totalPasses: Int
    public let passOneArguments: [String]?
    public let resolvedWidth: Int
    public let resolvedHeight: Int
    public let effectiveDuration: TimeInterval
    public let warnings: [String]

    public func shellDisplayCommand(executableName: String = "ffmpeg") -> String {
        ([executableName] + arguments).map { escapeForDisplay($0) }.joined(separator: " ")
    }

    private func escapeForDisplay(_ arg: String) -> String {
        let safeChars = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./:=+,"))
        if !arg.isEmpty && arg.unicodeScalars.allSatisfy({ safeChars.contains($0) }) {
            return arg
        }
        let escaped = arg.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }
}

public enum CustomArgumentsValidator {
    private static let forbiddenCharacters = CharacterSet(charactersIn: ";|&`$<>\n\r")
    private static let reservedFlags: Set<String> = ["-i", "-y", "-n", "-progress", "-nostats"]

    public static func parseAndValidate(_ raw: String) throws -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if trimmed.rangeOfCharacter(from: forbiddenCharacters) != nil {
            throw JobError(
                title: "Invalid Custom FFmpeg Arguments",
                userMessage: "Custom FFmpeg arguments cannot contain shell operators (;, |, &, $, `, <, >).",
                technicalDetails: "Rejected raw input: \(trimmed)"
            )
        }

        let tokens = try tokenize(trimmed)
        for token in tokens {
            if reservedFlags.contains(token.lowercased()) || token.lowercased().hasPrefix("pipe:") {
                throw JobError(
                    title: "Reserved FFmpeg Flag",
                    userMessage: "The flag “\(token)” is managed automatically by FramePress and cannot be overridden in custom arguments.",
                    technicalDetails: "Reserved token: \(token)"
                )
            }
        }
        return tokens
    }

    private static func tokenize(_ input: String) throws -> [String] {
        var result: [String] = []
        var current = ""
        var quote: Character? = nil
        var escaping = false

        for ch in input {
            if escaping {
                current.append(ch)
                escaping = false
                continue
            }
            if ch == "\\" && quote != "'" {
                escaping = true
                continue
            }
            if let q = quote {
                if ch == q {
                    quote = nil
                } else {
                    current.append(ch)
                }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch.isWhitespace {
                if !current.isEmpty {
                    result.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }

        if quote != nil {
            throw JobError(
                title: "Unclosed Quote in Custom Arguments",
                userMessage: "Please close all quotes in the custom FFmpeg arguments field."
            )
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }
}

public enum FFmpegCommandBuilder {
    public static func buildCommand(
        source: VideoMetadata,
        inputURL: URL,
        outputURL: URL,
        settings: CompressionSettings,
        capabilities: FFmpegCapabilities,
        passLogPrefix: URL? = nil
    ) throws -> FFmpegCommandPlan {
        // Validate dimensions
        let dims = settings.resolvedDimensions(for: source)
        guard dims.width >= 16, dims.height >= 16, dims.width <= 16384, dims.height <= 16384 else {
            throw JobError(
                title: "Invalid Target Resolution",
                userMessage: "Resolution \(dims.width) × \(dims.height) is outside supported bounds (16–16384 px)."
            )
        }

        // Validate container & codec compatibility
        guard settings.videoCodec.isCompatible(with: settings.container) else {
            throw JobError(
                title: "Incompatible Codec & Container",
                userMessage: "\(settings.videoCodec.rawValue) cannot be stored in a \(settings.container.rawValue) container.",
                suggestion: "Switch to a compatible container or video codec."
            )
        }

        // Validate encoder availability if capabilities were detected
        if !capabilities.availableEncoders.isEmpty {
            guard capabilities.isCodecAvailableAtAll(settings.videoCodec) else {
                throw JobError(
                    title: "Encoder Unavailable",
                    userMessage: "The \(settings.videoCodec.rawValue) encoder is not available in the bundled FFmpeg build.",
                    technicalDetails: "Available encoders count: \(capabilities.availableEncoders.count)"
                )
            }
        }

        let customArgs: [String] = settings.expertModeEnabled
            ? try CustomArgumentsValidator.parseAndValidate(settings.customFFmpegArguments)
            : []

        var warnings: [String] = []
        let canStreamCopy = settings.videoCodec == .copy
            && !settings.hasTransformFilters
            && settings.frameRate == .original

        if settings.videoCodec == .copy && !canStreamCopy {
            warnings.append("Stream copy disabled because resizing, cropping, or frame-rate changes require re-encoding.")
        }

        let effectiveVideoCodec: VideoCodecOption = (settings.videoCodec == .copy && !canStreamCopy) ? .h264 : settings.videoCodec
        let effectiveDuration = settings.effectiveDuration(for: source)

        var args: [String] = ["-y", "-hide_banner"]

        // Hardware decoding when faster encoding is selected and compatible
        if settings.processingMode == .fasterEncoding
            && capabilities.supportsVideoToolbox
            && effectiveVideoCodec != .copy
            && !source.videoCodec.lowercased().contains("gif")
        {
            args += ["-hwaccel", "videotoolbox"]
        }

        // Trimming before -i for fast seek
        if settings.trimEnabled && settings.trimStartSeconds > 0 {
            args += ["-ss", String(format: "%.3f", settings.trimStartSeconds)]
        }

        args += ["-i", inputURL.path]

        if settings.trimEnabled {
            let start = max(0, settings.trimStartSeconds)
            if let end = settings.trimEndSeconds, end > start {
                args += ["-t", String(format: "%.3f", end - start)]
            }
        }

        // Stream mapping
        args += ["-map", "0:v:0"]
        if source.hasAudio && settings.audioCodec != .none {
            args += ["-map", "0:a?"]
        }

        // Video Filtergraph
        if effectiveVideoCodec != .copy {
            let filters = buildVideoFilterChain(source: source, targetWidth: dims.width, targetHeight: dims.height, settings: settings)
            if !filters.isEmpty {
                args += ["-vf", filters]
            }
        }

        // Frame rate
        if let fps = settings.frameRate.numericValue, effectiveVideoCodec != .copy {
            args += ["-r", formatFPS(fps)]
        }

        // Video Codec & Quality / Target Size
        let estimate = CompressionEstimator.estimate(for: source, settings: settings)
        let targetBitrateKbps = settings.useTargetFileSize ? (estimate.recommendedVideoBitrateKbps ?? 1500) : settings.videoBitrateKbps

        args += buildVideoEncoderArguments(
            codec: effectiveVideoCodec,
            settings: settings,
            capabilities: capabilities,
            targetBitrateKbps: targetBitrateKbps,
            container: settings.container
        )

        // Audio Codec
        if source.hasAudio && settings.audioCodec != .none {
            args += buildAudioArguments(source: source, settings: settings, warnings: &warnings)
        } else {
            args += ["-an"]
        }

        // Subtitles
        if settings.preserveSubtitles && source.hasSubtitles {
            args += buildSubtitleArguments(source: source, container: settings.container, warnings: &warnings)
        } else {
            args += ["-sn"]
        }

        // Metadata
        if settings.preserveMetadata {
            args += ["-map_metadata", "0"]
        } else {
            args += ["-map_metadata", "-1"]
        }

        // Container faststart for MP4/MOV
        if settings.container == .mp4 || settings.container == .mov {
            args += ["-movflags", "+faststart"]
        }

        // Expert custom arguments
        if !customArgs.isEmpty {
            args += customArgs
        }

        // Two-pass support for target file size with libx264 / libx265 when passLogPrefix is provided
        var passOneArgs: [String]? = nil
        if settings.useTargetFileSize,
           let passLogPrefix,
           settings.processingMode == .maximumQuality,
           (effectiveVideoCodec == .h264 || effectiveVideoCodec == .h265),
           targetBitrateKbps != nil
        {
            var p1 = args
            if effectiveVideoCodec == .h264 {
                p1 += ["-pass", "1", "-passlogfile", passLogPrefix.path]
                args += ["-pass", "2", "-passlogfile", passLogPrefix.path]
            } else {
                let statsFile = passLogPrefix.path + "_x265.log"
                p1 += ["-x265-params", "pass=1:stats=\(statsFile):no-info=1"]
                args += ["-x265-params", "pass=2:stats=\(statsFile)"]
            }
            p1 += ["-an", "-sn", "-progress", "pipe:1", "-nostats", "-f", "null", "/dev/null"]
            passOneArgs = p1
        }

        // Machine-readable progress
        args += ["-progress", "pipe:1", "-nostats", outputURL.path]

        return FFmpegCommandPlan(
            arguments: args,
            totalPasses: passOneArgs == nil ? 1 : 2,
            passOneArguments: passOneArgs,
            resolvedWidth: dims.width,
            resolvedHeight: dims.height,
            effectiveDuration: effectiveDuration,
            warnings: warnings
        )
    }

    public static func buildVideoFilterChain(
        source: VideoMetadata,
        targetWidth: Int,
        targetHeight: Int,
        settings: CompressionSettings
    ) -> String {
        let needsResizeOrAspect = !settings.preserveOriginalResolution || settings.aspectRatioPreset != .original
        let needsEvenAlignment = (source.displayWidth % 2 != 0) || (source.displayHeight % 2 != 0)

        guard needsResizeOrAspect else {
            if needsEvenAlignment {
                return "scale=trunc(iw/2)*2:trunc(ih/2)*2:flags=lanczos,setsar=1"
            }
            return ""
        }

        switch settings.transformMode {
        case .cropToFill:
            let normX = min(max((settings.cropOffsetX + 1.0) / 2.0, 0.0), 1.0)
            let normY = min(max((settings.cropOffsetY + 1.0) / 2.0, 0.0), 1.0)
            let nx = String(format: "%.4f", normX)
            let ny = String(format: "%.4f", normY)
            // Compute largest centered/positioned crop matching targetWidth:targetHeight, then Lanczos scale
            let ratioExpr = "\(targetWidth)/\(targetHeight)"
            let cropW = "if(gte(iw/ih,\(ratioExpr)),ih*\(targetWidth)/\(targetHeight),iw)"
            let cropH = "if(gte(iw/ih,\(ratioExpr)),ih,iw*\(targetHeight)/\(targetWidth))"
            let cropX = "(iw-ow)*\(nx)"
            let cropY = "(ih-oh)*\(ny)"
            return "crop='\(cropW)':'\(cropH)':'\(cropX)':'\(cropY)',scale=\(targetWidth):\(targetHeight):flags=lanczos,setsar=1"

        case .fitWithPadding:
            switch settings.paddingStyle {
            case .black:
                return "scale=\(targetWidth):\(targetHeight):force_original_aspect_ratio=decrease:flags=lanczos,pad=\(targetWidth):\(targetHeight):(ow-iw)/2:(oh-ih)/2:color=black,setsar=1"
            case .customColor:
                let hex = settings.paddingColor.ffmpegHex
                return "scale=\(targetWidth):\(targetHeight):force_original_aspect_ratio=decrease:flags=lanczos,pad=\(targetWidth):\(targetHeight):(ow-iw)/2:(oh-ih)/2:color=\(hex),setsar=1"
            case .blurred:
                return "split=2[bg][fg];[bg]scale=\(targetWidth):\(targetHeight):force_original_aspect_ratio=increase:flags=bilinear,crop=\(targetWidth):\(targetHeight),gblur=sigma=28,eq=brightness=-0.10[bgblur];[fg]scale=\(targetWidth):\(targetHeight):force_original_aspect_ratio=decrease:flags=lanczos[fgscaled];[bgblur][fgscaled]overlay=(W-w)/2:(H-h)/2,setsar=1"
            }

        case .stretch:
            return "scale=\(targetWidth):\(targetHeight):flags=lanczos,setsar=1"
        }
    }

    private static func buildVideoEncoderArguments(
        codec: VideoCodecOption,
        settings: CompressionSettings,
        capabilities: FFmpegCapabilities,
        targetBitrateKbps: Int?,
        container: OutputContainer
    ) -> [String] {
        let useHardware = settings.processingMode == .fasterEncoding && codec.supportsHardwareAcceleration
        let crf = settings.effectiveCRF

        switch codec {
        case .copy:
            return ["-c:v", "copy"]

        case .h264:
            if useHardware && (capabilities.availableEncoders.isEmpty || capabilities.availableEncoders.contains("h264_videotoolbox")) {
                var args = ["-c:v", "h264_videotoolbox", "-allow_sw", "1", "-pix_fmt", "yuv420p"]
                if let kbps = targetBitrateKbps {
                    args += ["-b:v", "\(kbps)k", "-maxrate", "\(Int(Double(kbps) * 1.45))k", "-bufsize", "\(kbps * 2)k"]
                } else {
                    args += ["-q:v", "\(settings.preset.videoToolboxQuality)"]
                }
                return args
            } else {
                var args = ["-c:v", "libx264", "-preset", settings.encoderSpeed.rawValue, "-pix_fmt", "yuv420p"]
                if let kbps = targetBitrateKbps {
                    args += ["-b:v", "\(kbps)k", "-maxrate", "\(Int(Double(kbps) * 1.45))k", "-bufsize", "\(kbps * 2)k"]
                } else {
                    args += ["-crf", "\(crf)"]
                }
                return args
            }

        case .h265:
            var args: [String] = []
            if useHardware && (capabilities.availableEncoders.isEmpty || capabilities.availableEncoders.contains("hevc_videotoolbox")) {
                args += ["-c:v", "hevc_videotoolbox", "-allow_sw", "1", "-pix_fmt", "yuv420p"]
                if let kbps = targetBitrateKbps {
                    args += ["-b:v", "\(kbps)k", "-maxrate", "\(Int(Double(kbps) * 1.45))k", "-bufsize", "\(kbps * 2)k"]
                } else {
                    args += ["-q:v", "\(settings.preset.videoToolboxQuality)"]
                }
            } else {
                args += ["-c:v", "libx265", "-preset", settings.encoderSpeed.rawValue, "-pix_fmt", "yuv420p"]
                if let kbps = targetBitrateKbps {
                    args += ["-b:v", "\(kbps)k", "-maxrate", "\(Int(Double(kbps) * 1.45))k", "-bufsize", "\(kbps * 2)k"]
                } else {
                    args += ["-crf", "\(crf)"]
                }
            }
            if container == .mp4 || container == .mov {
                args += ["-tag:v", "hvc1"]
            }
            return args

        case .av1:
            var args = ["-c:v", "libsvtav1", "-preset", "\(settings.encoderSpeed.svtAv1Preset)", "-pix_fmt", "yuv420p"]
            if let kbps = targetBitrateKbps {
                args += ["-b:v", "\(kbps)k"]
            } else {
                args += ["-crf", "\(crf)"]
            }
            return args

        case .prores:
            if useHardware && capabilities.availableEncoders.contains("prores_videotoolbox") {
                return ["-c:v", "prores_videotoolbox", "-profile:v", "\(settings.proresProfile.ffmpegProfileIndex)"]
            }
            return ["-c:v", "prores_ks", "-profile:v", "\(settings.proresProfile.ffmpegProfileIndex)"]

        case .vp9:
            var args = ["-c:v", "libvpx-vp9", "-deadline", "good", "-cpu-used", "2", "-row-mt", "1", "-pix_fmt", "yuv420p"]
            if let kbps = targetBitrateKbps {
                args += ["-b:v", "\(kbps)k"]
            } else {
                args += ["-crf", "\(crf)", "-b:v", "0"]
            }
            return args
        }
    }

    private static func buildAudioArguments(
        source: VideoMetadata,
        settings: CompressionSettings,
        warnings: inout [String]
    ) -> [String] {
        var desired = settings.audioCodec
        let srcCodec = (source.primaryAudioCodec ?? "").lowercased()

        // Ensure container compatibility
        if !settings.container.supportedAudioCodecs.contains(desired) {
            desired = settings.container.defaultAudioCodec
            warnings.append("Audio codec switched to \(desired.rawValue) for \(settings.container.rawValue) compatibility.")
        }

        if desired == .copy {
            let compatibleWithMP4MOV = ["aac", "mp3", "alac", "ac3", "eac3"]
            let compatibleWithWebM = ["opus", "vorbis"]
            if (settings.container == .mp4 || settings.container == .mov) && !compatibleWithMP4MOV.contains(srcCodec) {
                desired = .aac
                warnings.append("Source audio (\(srcCodec)) cannot be stream-copied into \(settings.container.rawValue); transcoding to AAC.")
            } else if settings.container == .webm && !compatibleWithWebM.contains(srcCodec) {
                desired = .opus
                warnings.append("Source audio (\(srcCodec)) cannot be stream-copied into WEBM; transcoding to Opus.")
            } else {
                return ["-c:a", "copy"]
            }
        }

        guard let codecName = desired.ffmpegCodecName else {
            return ["-an"]
        }
        var args = ["-c:a", codecName]
        if desired.usesBitrate {
            args += ["-b:a", "\(settings.audioBitrateKbps)k"]
        }
        return args
    }

    private static func buildSubtitleArguments(
        source: VideoMetadata,
        container: OutputContainer,
        warnings: inout [String]
    ) -> [String] {
        let textSubCodecs: Set<String> = ["subrip", "srt", "ass", "ssa", "mov_text", "webvtt", "text"]
        switch container {
        case .mkv:
            return ["-map", "0:s?", "-c:s", "copy"]
        case .mp4, .mov:
            let hasTextSubs = source.subtitleStreams.contains { textSubCodecs.contains($0.codecName.lowercased()) }
            if hasTextSubs {
                return ["-map", "0:s?", "-c:s", "mov_text"]
            }
            warnings.append("Bitmap subtitle tracks cannot be muxed into \(container.rawValue) and were omitted.")
            return ["-sn"]
        case .webm:
            warnings.append("WEBM does not support preserving muxed subtitle streams.")
            return ["-sn"]
        }
    }

    private static func formatFPS(_ fps: Double) -> String {
        if (fps - fps.rounded()).magnitude < 0.01 {
            return "\(Int(fps.rounded()))"
        }
        return String(format: "%.3f", fps)
    }
}
