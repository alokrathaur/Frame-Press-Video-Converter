import AppKit
import AVFoundation
import Foundation

public final class VideoMetadataService: Sendable {
    private let ffprobeService: FFprobeService

    public init(ffprobeService: FFprobeService = FFprobeService()) {
        self.ffprobeService = ffprobeService
    }

    public func importVideo(at url: URL) async throws -> VideoFile {
        let metadata = try await ffprobeService.inspect(url: url)
        let thumbnailURL = await generateThumbnail(for: url, metadata: metadata)
        return VideoFile(url: url, metadata: metadata, thumbnailURL: thumbnailURL)
    }

    public func generateThumbnail(for url: URL, metadata: VideoMetadata) async -> URL? {
        let thumbDir = FileManagerService.thumbnailsDirectory
        try? FileManager.default.createDirectory(at: thumbDir, withIntermediateDirectories: true)
        let dest = thumbDir.appendingPathComponent("\(UUID().uuidString).jpg")

        let seekSeconds = min(max(metadata.duration * 0.12, 0.2), 10.0)

        // Try AVFoundation first for native containers (fast hardware decode)
        if SupportedVideoFormat.isAVFoundationContainer(url) {
            if let cgImage = await generateAVFoundationThumbnail(url: url, at: seekSeconds) {
                if saveJPEG(cgImage: cgImage, to: dest) {
                    return dest
                }
            }
        }

        // Fallback to bundled FFmpeg (handles MKV, AVI, WEBM, FLV, WMV, TS, GIF, etc.)
        guard let binaries = FFmpegBinaryLocator.locate() else { return nil }
        let args = [
            "-y",
            "-ss", String(format: "%.2f", seekSeconds),
            "-i", url.path,
            "-frames:v", "1",
            "-vf", "scale='min(480,iw)':-2",
            "-q:v", "4",
            dest.path
        ]

        let ok = await runFFmpegQuick(executable: binaries.ffmpegURL, arguments: args)
        if ok && FileManager.default.fileExists(atPath: dest.path) {
            return dest
        }

        // Retry at 0.0s if seek past short video failed
        let retryArgs = [
            "-y",
            "-i", url.path,
            "-frames:v", "1",
            "-vf", "scale='min(480,iw)':-2",
            "-q:v", "4",
            dest.path
        ]
        let okRetry = await runFFmpegQuick(executable: binaries.ffmpegURL, arguments: retryArgs)
        return (okRetry && FileManager.default.fileExists(atPath: dest.path)) ? dest : nil
    }

    private func generateAVFoundationThumbnail(url: URL, at seconds: TimeInterval) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        let cmTime = CMTime(seconds: seconds, preferredTimescale: 600)
        do {
            let (image, _) = try await generator.image(at: cmTime)
            return image
        } catch {
            return nil
        }
    }

    private func saveJPEG(cgImage: CGImage, to url: URL) -> Bool {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else {
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    private func runFFmpegQuick(executable: URL, arguments: [String]) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                process.standardOutput = Pipe()
                process.standardError = Pipe()
                do {
                    try process.run()
                    process.waitUntilExit()
                    continuation.resume(returning: process.terminationStatus == 0)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }
}
