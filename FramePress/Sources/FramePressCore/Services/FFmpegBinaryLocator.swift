import Foundation

public struct FFmpegCapabilities: Sendable, Equatable {
    public let availableEncoders: Set<String>
    public let availableHardwareAccels: Set<String>
    public let ffmpegVersion: String
    public let isBundledBinary: Bool

    public var supportsVideoToolbox: Bool {
        availableHardwareAccels.contains("videotoolbox")
    }

    public func isSupported(_ codec: VideoCodecOption, mode: ProcessingMode) -> Bool {
        switch (codec, mode) {
        case (.copy, _):
            return true
        case (.h264, .maximumQuality):
            return availableEncoders.contains("libx264")
        case (.h264, .fasterEncoding):
            return availableEncoders.contains("h264_videotoolbox") || availableEncoders.contains("libx264")
        case (.h265, .maximumQuality):
            return availableEncoders.contains("libx265")
        case (.h265, .fasterEncoding):
            return availableEncoders.contains("hevc_videotoolbox") || availableEncoders.contains("libx265")
        case (.av1, _):
            return availableEncoders.contains("libsvtav1") || availableEncoders.contains("libaom-av1")
        case (.prores, .fasterEncoding):
            return availableEncoders.contains("prores_videotoolbox") || availableEncoders.contains("prores_ks")
        case (.prores, .maximumQuality):
            return availableEncoders.contains("prores_ks") || availableEncoders.contains("prores")
        case (.vp9, _):
            return availableEncoders.contains("libvpx-vp9")
        }
    }

    public func isCodecAvailableAtAll(_ codec: VideoCodecOption) -> Bool {
        isSupported(codec, mode: .maximumQuality) || isSupported(codec, mode: .fasterEncoding)
    }

    public func isAudioCodecAvailable(_ audio: AudioCodecOption) -> Bool {
        guard let name = audio.ffmpegCodecName else { return true }
        if name == "copy" { return true }
        return availableEncoders.contains(name)
    }

    public static let empty = FFmpegCapabilities(
        availableEncoders: [],
        availableHardwareAccels: [],
        ffmpegVersion: "Unavailable",
        isBundledBinary: false
    )
}

public enum FFmpegBinaryLocator {
    public struct LocatedBinaries: Sendable {
        public let ffmpegURL: URL
        public let ffprobeURL: URL
        public let isBundled: Bool
    }

    public static func locate() -> LocatedBinaries? {
        let fm = FileManager.default
        var candidateRoots: [(URL, Bool)] = []

        // 1. Inside .app bundle Contents/Resources/FFmpeg/bin
        if let resourceURL = Bundle.main.resourceURL {
            candidateRoots.append((resourceURL.appendingPathComponent("FFmpeg/bin", isDirectory: true), true))
        }

        // 2. Relative to executable (SwiftPM / dev runs)
        let execDir = Bundle.main.executableURL?.deletingLastPathComponent()
        if let execDir {
            candidateRoots.append((execDir.appendingPathComponent("FFmpeg/bin", isDirectory: true), true))
            // Walk up up to 5 levels to find FramePress/Resources/FFmpeg/bin during swift test/run
            var dir = execDir
            for _ in 0..<6 {
                let candidate = dir.appendingPathComponent("FramePress/Resources/FFmpeg/bin", isDirectory: true)
                candidateRoots.append((candidate, true))
                dir = dir.deletingLastPathComponent()
            }
        }

        // 3. Current working directory
        let cwdCandidate = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("FramePress/Resources/FFmpeg/bin", isDirectory: true)
        candidateRoots.append((cwdCandidate, true))

        // 4. Fallback system paths (development only)
        candidateRoots.append((URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true), false))
        candidateRoots.append((URL(fileURLWithPath: "/usr/local/bin", isDirectory: true), false))

        for (dir, isBundled) in candidateRoots {
            let ffmpeg = dir.appendingPathComponent("ffmpeg")
            let ffprobe = dir.appendingPathComponent("ffprobe")
            if fm.isExecutableFile(atPath: ffmpeg.path) && fm.isExecutableFile(atPath: ffprobe.path) {
                return LocatedBinaries(ffmpegURL: ffmpeg, ffprobeURL: ffprobe, isBundled: isBundled)
            }
        }
        return nil
    }

    public static func detectCapabilities() async -> FFmpegCapabilities {
        guard let binaries = locate() else {
            return .empty
        }

        async let versionOut = runCapture(executable: binaries.ffmpegURL, arguments: ["-version"])
        async let encodersOut = runCapture(executable: binaries.ffmpegURL, arguments: ["-hide_banner", "-encoders"])
        async let hwaccelsOut = runCapture(executable: binaries.ffmpegURL, arguments: ["-hide_banner", "-hwaccels"])

        let versionLine = (await versionOut).components(separatedBy: .newlines).first ?? "FFmpeg"
        let encodersRaw = await encodersOut
        let hwaccelsRaw = await hwaccelsOut

        var encoders = Set<String>()
        for line in encodersRaw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Format: " V....D libx264 ..." or " A....D aac ..."
            guard trimmed.count > 8 else { continue }
            let first = trimmed.first
            guard first == "V" || first == "A" || first == "S" else { continue }
            let parts = trimmed.split(whereSeparator: \.isWhitespace)
            if parts.count >= 2 && parts[0].count == 6 {
                encoders.insert(String(parts[1]))
            }
        }

        var hwaccels = Set<String>()
        for line in hwaccelsRaw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty && !trimmed.lowercased().contains("hardware acceleration") {
                hwaccels.insert(trimmed)
            }
        }

        return FFmpegCapabilities(
            availableEncoders: encoders,
            availableHardwareAccels: hwaccels,
            ffmpegVersion: versionLine,
            isBundledBinary: binaries.isBundled
        )
    }

    private static func runCapture(executable: URL, arguments: [String]) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    continuation.resume(returning: String(data: data, encoding: .utf8) ?? "")
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }
}
