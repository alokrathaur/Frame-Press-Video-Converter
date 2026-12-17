import Foundation

public final class FFprobeService: Sendable {
    public init() {}

    public func inspect(url: URL) async throws -> VideoMetadata {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw JobError(
                title: "File Not Found",
                userMessage: "The selected video file could not be found on disk.",
                technicalDetails: "Missing path: \(url.path)"
            )
        }

        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw JobError(
                title: "Permission Denied",
                userMessage: "FramePress does not have permission to read “\(url.lastPathComponent)”.",
                technicalDetails: "Unreadable file at: \(url.path)",
                suggestion: "Re-select the file using Browse Files so macOS grants access."
            )
        }

        guard let binaries = FFmpegBinaryLocator.locate() else {
            throw JobError(
                title: "FFprobe Unavailable",
                userMessage: "The internal media inspection engine (FFprobe) could not be located.",
                technicalDetails: "FFprobe executable missing from bundle resources."
            )
        }

        let arguments = [
            "-v", "error",
            "-print_format", "json",
            "-show_format",
            "-show_streams",
            url.path
        ]

        let output = try await runProcess(executable: binaries.ffprobeURL, arguments: arguments)

        guard output.exitCode == 0 else {
            let errText = output.stderr.isEmpty ? output.stdout : output.stderr
            throw mapProbeError(stderr: errText, fileName: url.lastPathComponent)
        }

        guard let data = output.stdout.data(using: .utf8), !data.isEmpty else {
            throw JobError(
                title: "Corrupt or Empty Media",
                userMessage: "Could not read media headers from “\(url.lastPathComponent)”.",
                technicalDetails: "FFprobe returned empty JSON output."
            )
        }

        return try parseMetadata(jsonData: data, fileURL: url)
    }

    public func parseMetadata(jsonData: Data, fileURL: URL) throws -> VideoMetadata {
        let decoded: FFprobeResponse
        do {
            decoded = try JSONDecoder().decode(FFprobeResponse.self, from: jsonData)
        } catch {
            throw JobError(
                title: "Unrecognized Media Structure",
                userMessage: "“\(fileURL.lastPathComponent)” appears to be damaged or in an unreadable format.",
                technicalDetails: "JSON decode failure: \(error.localizedDescription)"
            )
        }

        let streams = decoded.streams ?? []
        let format = decoded.format

        // Pick primary video stream (ignore attached cover art pics)
        let videoStream = streams.first { stream in
            stream.codecType == "video" && (stream.disposition?.attachedPic ?? 0) == 0
        }

        guard let video = videoStream,
              let width = video.width, width > 0,
              let height = video.height, height > 0 else {
            throw JobError(
                title: "No Video Stream Found",
                userMessage: "“\(fileURL.lastPathComponent)” does not contain a valid video track.",
                technicalDetails: "FFprobe found \(streams.count) stream(s), none with valid video dimensions."
            )
        }

        let fileAttributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let diskSize = (fileAttributes?[.size] as? NSNumber)?.int64Value ?? 0
        let formatSize = Int64(format?.size ?? "") ?? 0
        let fileSize = formatSize > 0 ? formatSize : diskSize

        let formatDuration = Double(format?.duration ?? "") ?? 0
        let streamDuration = Double(video.duration ?? "") ?? 0
        let duration = max(formatDuration, streamDuration, 0)

        let overallBitrate = Int64(format?.bitRate ?? "") ?? {
            if duration > 0 && fileSize > 0 {
                return Int64((Double(fileSize) * 8.0) / duration)
            }
            return 0
        }()
        let videoBitrate = Int64(video.bitRate ?? "")

        let rotation = extractRotation(from: video)
        let avgFPS = parseFraction(video.avgFrameRate)
        let rFPS = parseFraction(video.rFrameRate)
        let effectiveFPS = avgFPS > 0 ? avgFPS : (rFPS > 0 ? rFPS : 30.0)
        let isVFR: Bool = {
            guard avgFPS > 0 && rFPS > 0 else { return false }
            return abs(avgFPS - rFPS) / max(avgFPS, rFPS) > 0.03
        }()

        let fpsDisplay: String = {
            if (effectiveFPS - effectiveFPS.rounded()).magnitude < 0.01 {
                return "\(Int(effectiveFPS.rounded())) fps"
            }
            return String(format: "%.2f fps", effectiveFPS)
        }()

        let audioStreams: [AudioStreamInfo] = streams.compactMap { s in
            guard s.codecType == "audio" else { return nil }
            return AudioStreamInfo(
                index: s.index,
                codecName: s.codecName ?? "unknown",
                codecLongName: s.codecLongName,
                channels: s.channels ?? 0,
                channelLayout: s.channelLayout,
                sampleRate: Int(s.sampleRate ?? "") ?? 0,
                bitrate: Int64(s.bitRate ?? ""),
                language: s.tags?["language"],
                title: s.tags?["title"]
            )
        }

        let subtitleStreams: [SubtitleStreamInfo] = streams.compactMap { s in
            guard s.codecType == "subtitle" else { return nil }
            return SubtitleStreamInfo(
                index: s.index,
                codecName: s.codecName ?? "unknown",
                codecLongName: s.codecLongName,
                language: s.tags?["language"],
                title: s.tags?["title"],
                isForced: (s.disposition?.forced ?? 0) == 1
            )
        }

        var mergedTags: [String: String] = [:]
        if let fTags = format?.tags {
            for (k, v) in fTags {
                mergedTags[k] = v
            }
        }
        if let vTags = video.tags {
            for (k, v) in vTags where mergedTags[k] == nil {
                mergedTags[k] = v
            }
        }

        return VideoMetadata(
            fileName: fileURL.lastPathComponent,
            filePath: fileURL.path,
            fileSize: fileSize,
            formatName: format?.formatName ?? fileURL.pathExtension.lowercased(),
            formatLongName: format?.formatLongName ?? fileURL.pathExtension.uppercased(),
            duration: duration,
            videoCodec: video.codecName ?? "unknown",
            videoCodecLongName: video.codecLongName,
            pixelFormat: video.pixFmt,
            colorSpace: video.colorSpace,
            codedWidth: width,
            codedHeight: height,
            rotation: rotation,
            frameRate: effectiveFPS,
            frameRateDisplay: fpsDisplay,
            isVariableFrameRate: isVFR,
            overallBitrate: overallBitrate,
            videoBitrate: videoBitrate,
            sampleAspectRatio: video.sampleAspectRatio,
            displayAspectRatio: video.displayAspectRatio,
            audioStreams: audioStreams,
            subtitleStreams: subtitleStreams,
            metadataTags: mergedTags
        )
    }

    private func extractRotation(from stream: FFprobeStream) -> Int {
        if let sideData = stream.sideDataList {
            for entry in sideData {
                if let rot = entry.rotation {
                    return normalizeRotation(rot)
                }
            }
        }
        if let rotateTag = stream.tags?["rotate"], let val = Int(rotateTag) {
            return normalizeRotation(val)
        }
        return 0
    }

    private func normalizeRotation(_ degrees: Int) -> Int {
        let mod = ((degrees % 360) + 360) % 360
        switch mod {
        case 45..<135: return 90
        case 135..<225: return 180
        case 225..<315: return 270
        default: return 0
        }
    }

    private func parseFraction(_ raw: String?) -> Double {
        guard let raw, !raw.isEmpty else { return 0 }
        let parts = raw.split(separator: "/")
        if parts.count == 2,
           let num = Double(parts[0]),
           let den = Double(parts[1]),
           den > 0 {
            return num / den
        }
        return Double(raw) ?? 0
    }

    private func mapProbeError(stderr: String, fileName: String) -> JobError {
        let lower = stderr.lowercased()
        if lower.contains("permission denied") {
            return JobError(
                title: "Permission Denied",
                userMessage: "macOS denied read access to “\(fileName)”.",
                technicalDetails: stderr,
                suggestion: "Re-import the file using Browse Files."
            )
        }
        if lower.contains("invalid data") || lower.contains("moov atom not found") || lower.contains("ebml header parsing failed") {
            return JobError(
                title: "Corrupt Video File",
                userMessage: "“\(fileName)” appears damaged or incomplete and cannot be decoded.",
                technicalDetails: stderr,
                suggestion: "Try a different copy of the file. Incomplete downloads often lack container headers."
            )
        }
        return JobError(
            title: "Unsupported or Unreadable File",
            userMessage: "FramePress could not inspect “\(fileName)”.",
            technicalDetails: stderr
        )
    }

    private struct ProcessOutput {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private func runProcess(executable: URL, arguments: [String]) async throws -> ProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments

                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe

                do {
                    try process.run()
                    final class Box: @unchecked Sendable {
                        var data = Data()
                    }
                    let outBox = Box()
                    let errBox = Box()
                    let group = DispatchGroup()
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    process.waitUntilExit()
                    group.wait()

                    continuation.resume(returning: ProcessOutput(
                        exitCode: process.terminationStatus,
                        stdout: String(data: outBox.data, encoding: .utf8) ?? "",
                        stderr: String(data: errBox.data, encoding: .utf8) ?? ""
                    ))
                } catch {
                    continuation.resume(throwing: JobError(
                        title: "Failed to Launch FFprobe",
                        userMessage: "Could not start the media inspection tool.",
                        technicalDetails: error.localizedDescription
                    ))
                }
            }
        }
    }
}

// MARK: - FFprobe JSON Decodable DTOs

private struct FFprobeResponse: Decodable {
    let streams: [FFprobeStream]?
    let format: FFprobeFormat?
}

private struct FFprobeFormat: Decodable {
    let formatName: String?
    let formatLongName: String?
    let duration: String?
    let size: String?
    let bitRate: String?
    let tags: [String: String]?

    enum CodingKeys: String, CodingKey {
        case formatName = "format_name"
        case formatLongName = "format_long_name"
        case duration, size
        case bitRate = "bit_rate"
        case tags
    }
}

private struct FFprobeStream: Decodable {
    let index: Int
    let codecType: String?
    let codecName: String?
    let codecLongName: String?
    let pixFmt: String?
    let colorSpace: String?
    let width: Int?
    let height: Int?
    let sampleAspectRatio: String?
    let displayAspectRatio: String?
    let rFrameRate: String?
    let avgFrameRate: String?
    let duration: String?
    let bitRate: String?
    let channels: Int?
    let channelLayout: String?
    let sampleRate: String?
    let tags: [String: String]?
    let disposition: FFprobeDisposition?
    let sideDataList: [FFprobeSideData]?

    enum CodingKeys: String, CodingKey {
        case index
        case codecType = "codec_type"
        case codecName = "codec_name"
        case codecLongName = "codec_long_name"
        case pixFmt = "pix_fmt"
        case colorSpace = "color_space"
        case width, height
        case sampleAspectRatio = "sample_aspect_ratio"
        case displayAspectRatio = "display_aspect_ratio"
        case rFrameRate = "r_frame_rate"
        case avgFrameRate = "avg_frame_rate"
        case duration
        case bitRate = "bit_rate"
        case channels
        case channelLayout = "channel_layout"
        case sampleRate = "sample_rate"
        case tags, disposition
        case sideDataList = "side_data_list"
    }
}

private struct FFprobeDisposition: Decodable {
    let attachedPic: Int?
    let forced: Int?

    enum CodingKeys: String, CodingKey {
        case attachedPic = "attached_pic"
        case forced
    }
}

private struct FFprobeSideData: Decodable {
    let rotation: Int?
}
