import AppKit
import AVFoundation
import CoreImage
import Foundation
import Vision

public enum VideoPreviewService {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Extracts an upright preview frame at `seconds` using AVFoundation when supported,
    /// or bundled FFmpeg as fallback for MKV, AVI, WEBM, FLV, WMV, etc.
    public static func extractFrame(for video: VideoFile, at seconds: TimeInterval, maxWidth: Int = 960) async -> NSImage? {
        let clampedTime = min(max(seconds, 0), max(video.metadata.duration - 0.05, 0))

        if video.isNativelyPlayableInAVPlayer {
            let asset = AVURLAsset(url: video.url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.15, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.15, preferredTimescale: 600)
            generator.maximumSize = CGSize(width: maxWidth, height: maxWidth)
            let time = CMTime(seconds: clampedTime, preferredTimescale: 600)
            if let (cgImage, _) = try? await generator.image(at: time) {
                return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            }
        }

        // FFmpeg frame extraction fallback
        guard let binaries = FFmpegBinaryLocator.locate() else { return nil }
        let outDir = FileManagerService.previewCacheDirectory
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let outURL = outDir.appendingPathComponent("frame_\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let args = [
            "-y",
            "-ss", String(format: "%.3f", clampedTime),
            "-i", video.url.path,
            "-frames:v", "1",
            "-vf", "scale='min(\(maxWidth),iw)':-2",
            "-q:v", "3",
            outURL.path
        ]

        let success = await runFFmpegFrame(executable: binaries.ffmpegURL, arguments: args)
        guard success, let image = NSImage(contentsOf: outURL) else { return nil }
        return image
    }

    /// Uses Apple's Vision framework locally to detect faces or salient subjects and compute
    /// normalized crop offsets (-1.0...1.0) so the primary subject remains centered.
    public static func detectSmartCropOffset(
        in image: NSImage,
        targetAspectRatio: Double
    ) async -> (offsetX: Double, offsetY: Double)? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let imgW = Double(cgImage.width)
        let imgH = Double(cgImage.height)
        guard imgW > 0, imgH > 0, targetAspectRatio > 0 else { return nil }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                let faceReq = VNDetectFaceRectanglesRequest()
                let saliencyReq = VNGenerateAttentionBasedSaliencyImageRequest()

                do {
                    try handler.perform([faceReq, saliencyReq])
                } catch {
                    continuation.resume(returning: nil)
                    return
                }

                // Vision coordinates: origin at bottom-left, normalized 0...1
                var subjectCenter: CGPoint?

                if let faces = faceReq.results, !faces.isEmpty {
                    let avgX = faces.map { $0.boundingBox.midX }.reduce(0, +) / Double(faces.count)
                    let avgY = faces.map { $0.boundingBox.midY }.reduce(0, +) / Double(faces.count)
                    subjectCenter = CGPoint(x: avgX, y: avgY)
                } else if let salient = saliencyReq.results?.first?.salientObjects?.first {
                    subjectCenter = CGPoint(x: salient.boundingBox.midX, y: salient.boundingBox.midY)
                }

                guard let center = subjectCenter else {
                    continuation.resume(returning: nil)
                    return
                }

                // Convert Vision bottom-left Y to top-left Y used by FFmpeg crop
                let topLeftX = center.x
                let topLeftY = 1.0 - center.y

                let srcAspect = imgW / imgH
                var normX = 0.5
                var normY = 0.5

                if srcAspect > targetAspectRatio {
                    // Horizontal crop: cropW / imgW = targetAspectRatio / srcAspect
                    let fracW = targetAspectRatio / srcAspect
                    let minCenter = fracW / 2.0
                    let maxCenter = 1.0 - fracW / 2.0
                    if maxCenter > minCenter {
                        normX = (topLeftX - minCenter) / (maxCenter - minCenter)
                    }
                } else if srcAspect < targetAspectRatio {
                    // Vertical crop: cropH / imgH = srcAspect / targetAspectRatio
                    let fracH = srcAspect / targetAspectRatio
                    let minCenter = fracH / 2.0
                    let maxCenter = 1.0 - fracH / 2.0
                    if maxCenter > minCenter {
                        normY = (topLeftY - minCenter) / (maxCenter - minCenter)
                    }
                }

                let offsetX = min(max(normX * 2.0 - 1.0, -1.0), 1.0)
                let offsetY = min(max(normY * 2.0 - 1.0, -1.0), 1.0)
                continuation.resume(returning: (offsetX, offsetY))
            }
        }
    }

    /// Generates a blurred, slightly darkened background image matching FFmpeg's blurred padding mode.
    public static func makeBlurredBackground(from image: NSImage, radius: Double = 22.0) -> NSImage? {
        guard let tiff = image.tiffRepresentation,
              let ciImage = CIImage(data: tiff) else { return nil }

        let clamped = ciImage.clampedToExtent()
        guard let blur = CIFilter(name: "CIGaussianBlur") else { return nil }
        blur.setValue(clamped, forKey: kCIInputImageKey)
        blur.setValue(radius, forKey: kCIInputRadiusKey)

        guard let blurred = blur.outputImage?.cropped(to: ciImage.extent) else { return nil }
        guard let darken = CIFilter(name: "CIExposureAdjust") else { return nil }
        darken.setValue(blurred, forKey: kCIInputImageKey)
        darken.setValue(-0.45, forKey: kCIInputEVKey)

        guard let output = darken.outputImage,
              let cgOut = ciContext.createCGImage(output, from: ciImage.extent) else { return nil }
        return NSImage(cgImage: cgOut, size: image.size)
    }

    private static func runFFmpegFrame(executable: URL, arguments: [String]) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = executable
                proc.arguments = arguments
                proc.standardOutput = Pipe()
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    continuation.resume(returning: proc.terminationStatus == 0)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }
}
