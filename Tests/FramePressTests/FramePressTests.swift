import Foundation
import Testing
@testable import FramePressCore

@Suite("FramePress Core & FFmpeg Integration Tests")
struct FramePressTests {

    // MARK: - Helpers

    static func makeTestWorkspace() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FramePressTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func runFFmpegFixture(_ args: [String]) throws {
        guard let binaries = FFmpegBinaryLocator.locate() else {
            throw JobError(title: "Missing Binaries", userMessage: "Bundled ffmpeg not found")
        }
        let process = Process()
        process.executableURL = binaries.ffmpegURL
        process.arguments = ["-y", "-hide_banner", "-loglevel", "error"] + args
        let errPipe = Pipe()
        process.standardOutput = Pipe()
        process.standardError = errPipe
        try process.run()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let msg = String(data: errData, encoding: .utf8) ?? ""
            throw JobError(title: "Fixture Failed", userMessage: msg)
        }
    }

    // MARK: - Unit Tests

    @Test("Compression presets return expected CRF values")
    func testPresetCRFValues() {
        #expect(CompressionPreset.maximumQuality.defaultCRF(for: .h264) == 18)
        #expect(CompressionPreset.highQuality.defaultCRF(for: .h264) == 20)
        #expect(CompressionPreset.balanced.defaultCRF(for: .h264) == 23)
        #expect(CompressionPreset.smallerFile.defaultCRF(for: .h264) == 26)
        #expect(CompressionPreset.extremeCompression.defaultCRF(for: .h264) == 30)

        #expect(CompressionPreset.maximumQuality.defaultCRF(for: .h265) == 20)
        #expect(CompressionPreset.highQuality.defaultCRF(for: .h265) == 23)
        #expect(CompressionPreset.balanced.defaultCRF(for: .h265) == 26)
        #expect(CompressionPreset.smallerFile.defaultCRF(for: .h265) == 29)
        #expect(CompressionPreset.extremeCompression.defaultCRF(for: .h265) == 32)
    }

    @Test("FFprobe JSON parser handles rotation, VFR, multi-audio, and subtitles")
    func testFFprobeJSONParsing() throws {
        let json = """
        {
          "streams": [
            {
              "index": 0,
              "codec_type": "video",
              "codec_name": "h264",
              "pix_fmt": "yuv420p",
              "width": 1920,
              "height": 1080,
              "r_frame_rate": "60/1",
              "avg_frame_rate": "42/1",
              "bit_rate": "8000000",
              "side_data_list": [{ "rotation": -90 }]
            },
            {
              "index": 1,
              "codec_type": "audio",
              "codec_name": "aac",
              "channels": 2,
              "channel_layout": "stereo",
              "sample_rate": "48000",
              "bit_rate": "128000",
              "tags": { "language": "eng" }
            },
            {
              "index": 2,
              "codec_type": "audio",
              "codec_name": "aac",
              "channels": 2,
              "sample_rate": "48000",
              "tags": { "language": "spa" }
            },
            {
              "index": 3,
              "codec_type": "subtitle",
              "codec_name": "subrip",
              "tags": { "language": "eng", "title": "English" }
            }
          ],
          "format": {
            "format_name": "mov,mp4,m4a,3gp,3g2,mj2",
            "format_long_name": "QuickTime / MOV",
            "duration": "12.5",
            "size": "12500000",
            "bit_rate": "8000000",
            "tags": { "title": "Sample Clip" }
          }
        }
        """.data(using: .utf8)!

        let service = FFprobeService()
        let meta = try service.parseMetadata(jsonData: json, fileURL: URL(fileURLWithPath: "/tmp/sample clip.mov"))
        #expect(meta.rotation == 270)
        #expect(meta.displayWidth == 1080)
        #expect(meta.displayHeight == 1920)
        #expect(meta.isVariableFrameRate == true)
        #expect(meta.audioStreams.count == 2)
        #expect(meta.subtitleStreams.count == 1)
        #expect(meta.metadataTags["title"] == "Sample Clip")
    }

    @Test("Custom arguments validator rejects shell injection and reserved flags")
    func testCustomArgsValidation() throws {
        let valid = try CustomArgumentsValidator.parseAndValidate("-tune film -g 60 -x264-params \"ref=4:bframes=3\"")
        #expect(valid == ["-tune", "film", "-g", "60", "-x264-params", "ref=4:bframes=3"])

        #expect(throws: JobError.self) {
            _ = try CustomArgumentsValidator.parseAndValidate("-tune film; rm -rf /")
        }
        #expect(throws: JobError.self) {
            _ = try CustomArgumentsValidator.parseAndValidate("-i /etc/passwd")
        }
        #expect(throws: JobError.self) {
            _ = try CustomArgumentsValidator.parseAndValidate("-progress pipe:1")
        }
    }

    @Test("Compression estimator computes savings and target size bitrate")
    func testCompressionEstimator() {
        let source = VideoMetadata(
            fileName: "big.mov",
            filePath: "/tmp/big.mov",
            fileSize: 500_000_000,
            formatName: "mov",
            formatLongName: "QuickTime",
            duration: 120,
            videoCodec: "h264",
            codedWidth: 1920,
            codedHeight: 1080,
            frameRate: 30,
            frameRateDisplay: "30 fps",
            overallBitrate: 33_300_000,
            audioStreams: [AudioStreamInfo(index: 1, codecName: "aac", channels: 2, sampleRate: 48000, bitrate: 128000)]
        )

        var settings = CompressionSettings()
        settings.videoCodec = .h265
        settings.preset = .balanced
        let est = CompressionEstimator.estimate(for: source, settings: settings)
        #expect(est.estimatedOutputSizeBytes < source.fileSize)
        #expect(est.estimatedCompressionPercentage > 30)

        settings.useTargetFileSize = true
        settings.targetFileSizeMB = 50
        let targetEst = CompressionEstimator.estimate(for: source, settings: settings)
        #expect(targetEst.estimatedOutputSizeBytes == 50_000_000)
        #expect((targetEst.recommendedVideoBitrateKbps ?? 0) > 2500)
    }

    @Test("Command builder constructs dynamic argument arrays without shell interpolation")
    func testCommandBuilderVariants() throws {
        let source = VideoMetadata(
            fileName: "my video (test).mov",
            filePath: "/tmp/my video (test).mov",
            fileSize: 50_000_000,
            formatName: "mov",
            formatLongName: "MOV",
            duration: 20,
            videoCodec: "h264",
            codedWidth: 1920,
            codedHeight: 1080,
            frameRate: 30,
            frameRateDisplay: "30 fps",
            overallBitrate: 20_000_000,
            audioStreams: [AudioStreamInfo(index: 1, codecName: "aac", channels: 2, sampleRate: 48000)]
        )
        let caps = FFmpegCapabilities(
            availableEncoders: ["libx264", "libx265", "h264_videotoolbox", "hevc_videotoolbox", "aac"],
            availableHardwareAccels: ["videotoolbox"],
            ffmpegVersion: "9.0.2",
            isBundledBinary: true
        )

        var s = CompressionSettings()
        s.videoCodec = .h265
        s.container = .mp4
        s.preserveOriginalResolution = false
        s.aspectRatioPreset = .ratio9x16
        s.targetWidth = 1080
        s.targetHeight = 1920
        s.transformMode = .cropToFill

        let plan = try FFmpegCommandBuilder.buildCommand(
            source: source,
            inputURL: URL(fileURLWithPath: source.filePath),
            outputURL: URL(fileURLWithPath: "/tmp/out 9_16.mp4"),
            settings: s,
            capabilities: caps
        )
        #expect(plan.arguments.contains("libx265"))
        #expect(plan.arguments.contains("hvc1"))
        #expect(plan.arguments.contains("-progress"))
        #expect(plan.arguments.contains("pipe:1"))
        #expect(plan.arguments.contains { $0.contains("scale=1080:1920:flags=lanczos") })
    }

    @Test("FileManagerService avoids overwriting source or existing exports")
    func testUniqueOutputURLResolution() throws {
        let dir = try Self.makeTestWorkspace()
        defer { try? FileManager.default.removeItem(at: dir) }

        let src = dir.appendingPathComponent("clip.mp4")
        try Data("src".utf8).write(to: src)

        var export = ExportSettings(outputDirectoryPath: dir.path, customFilename: "", filenameSuffix: "_compressed", overwritePolicy: .autoRename)
        let first = try FileManagerService.resolveOutputURL(for: src, container: .mp4, exportSettings: export)
        #expect(first.lastPathComponent == "clip_compressed.mp4")
        try Data("out1".utf8).write(to: first)

        let second = try FileManagerService.resolveOutputURL(for: src, container: .mp4, exportSettings: export)
        #expect(second.lastPathComponent == "clip_compressed (2).mp4")

        export.overwritePolicy = OverwritePolicy.failIfExists
        #expect(throws: JobError.self) {
            _ = try FileManagerService.resolveOutputURL(for: src, container: .mp4, exportSettings: export)
        }
    }

    // MARK: - Real FFmpeg / FFprobe Integration Tests

    @Test("Bundled FFmpeg & FFprobe binaries exist and detect Apple Silicon capabilities")
    func testBundledCapabilities() async {
        let located = FFmpegBinaryLocator.locate()
        #expect(located != nil)
        #expect(located?.isBundled == true)

        let caps = await FFmpegBinaryLocator.detectCapabilities()
        #expect(caps.availableEncoders.contains("libx264"))
        #expect(caps.availableEncoders.contains("libx265"))
        #expect(caps.availableEncoders.contains("h264_videotoolbox"))
        #expect(caps.availableEncoders.contains("hevc_videotoolbox"))
        #expect(caps.supportsVideoToolbox == true)
    }

    @Test("End-to-end MOV, MKV, AVI compression, 4K, Vertical/Square Resize, No-Audio, Multi-Audio, Subtitles, VFR & Corrupt Handling")
    func testEndToEndVideoProcessingSuite() async throws {
        let work = try Self.makeTestWorkspace()
        defer { try? FileManager.default.removeItem(at: work) }

        let caps = await FFmpegBinaryLocator.detectCapabilities()
        let probe = FFprobeService()
        let ffmpeg = FFmpegService()

        // 1. Create MOV (high-bitrate 1080p) with spaces in name
        let movURL = work.appendingPathComponent("sample input 1080p.mov")
        try Self.runFFmpegFixture([
            "-f", "lavfi", "-i", "testsrc2=size=1920x1080:rate=30:duration=2",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
            "-c:v", "libx264", "-crf", "14", "-preset", "ultrafast",
            "-c:a", "aac", "-b:a", "192k",
            movURL.path
        ])

        let movMeta = try await probe.inspect(url: movURL)
        #expect(movMeta.displayWidth == 1920)
        #expect(movMeta.displayHeight == 1080)
        #expect(movMeta.hasAudio == true)

        // Compress MOV -> MP4 H.265 preserving resolution
        var hevcSettings = CompressionSettings()
        hevcSettings.container = .mp4
        hevcSettings.videoCodec = .h265
        hevcSettings.preset = .smallerFile
        hevcSettings.encoderSpeed = .ultrafast

        let movOut = work.appendingPathComponent("compressed_hevc.mp4")
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func increment() {
                lock.lock()
                value += 1
                lock.unlock()
            }
            var count: Int {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
        }
        let progressCounter = Counter()

        let hevcResult = try await ffmpeg.execute(
            jobID: UUID(),
            source: movMeta,
            inputURL: movURL,
            outputURL: movOut,
            settings: hevcSettings,
            capabilities: caps
        ) { _ in
            progressCounter.increment()
        }

        #expect(progressCounter.count > 0)
        #expect(hevcResult.outputWidth == 1920)
        #expect(hevcResult.outputHeight == 1080)
        #expect(hevcResult.outputSizeBytes < movMeta.fileSize)
        #expect(FileManager.default.fileExists(atPath: movURL.path))

        // 2. MKV with 2 audio tracks + SRT subtitles -> MP4
        let srtURL = work.appendingPathComponent("subs.srt")
        try "1\n00:00:00,100 --> 00:00:01,800\nHello FramePress\n".write(to: srtURL, atomically: true, encoding: .utf8)

        let mkvURL = work.appendingPathComponent("multi_track.mkv")
        try Self.runFFmpegFixture([
            "-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30:duration=2",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
            "-f", "lavfi", "-i", "sine=frequency=880:duration=2",
            "-i", srtURL.path,
            "-map", "0:v", "-map", "1:a", "-map", "2:a", "-map", "3:s",
            "-c:v", "libx264", "-preset", "ultrafast", "-c:a", "aac", "-c:s", "srt",
            mkvURL.path
        ])
        let mkvMeta = try await probe.inspect(url: mkvURL)
        #expect(mkvMeta.audioStreams.count == 2)
        #expect(mkvMeta.subtitleStreams.count == 1)

        var mkvToMp4 = CompressionSettings()
        mkvToMp4.container = .mp4
        mkvToMp4.videoCodec = .h264
        mkvToMp4.encoderSpeed = .ultrafast
        mkvToMp4.preserveSubtitles = true
        let mkvOut = work.appendingPathComponent("from_mkv.mp4")
        _ = try await ffmpeg.execute(
            jobID: UUID(),
            source: mkvMeta,
            inputURL: mkvURL,
            outputURL: mkvOut,
            settings: mkvToMp4,
            capabilities: caps
        ) { _ in }
        let mkvOutMeta = try await probe.inspect(url: mkvOut)
        #expect(mkvOutMeta.audioStreams.count == 2)
        #expect(mkvOutMeta.subtitleStreams.count == 1)

        // 3. AVI input -> MP4
        let aviURL = work.appendingPathComponent("legacy.avi")
        try Self.runFFmpegFixture([
            "-f", "lavfi", "-i", "testsrc2=size=640x480:rate=25:duration=1.5",
            "-f", "lavfi", "-i", "sine=frequency=330:duration=1.5",
            "-c:v", "mpeg4", "-c:a", "mp3",
            aviURL.path
        ])
        let aviMeta = try await probe.inspect(url: aviURL)
        let aviOut = work.appendingPathComponent("from_avi.mp4")
        var aviSettings = CompressionSettings()
        aviSettings.videoCodec = .h264
        aviSettings.encoderSpeed = .ultrafast
        let aviRes = try await ffmpeg.execute(
            jobID: UUID(),
            source: aviMeta,
            inputURL: aviURL,
            outputURL: aviOut,
            settings: aviSettings,
            capabilities: caps
        ) { _ in }
        #expect(aviRes.outputWidth == 640)
        #expect(aviRes.outputHeight == 480)

        // 4. Resize & Aspect Ratios: 16:9 -> 9:16 Crop to Fill + Blurred Padding + Square 1:1
        var crop916 = CompressionSettings()
        crop916.videoCodec = .h264
        crop916.encoderSpeed = .ultrafast
        crop916.preserveOriginalResolution = false
        crop916.aspectRatioPreset = .ratio9x16
        crop916.targetWidth = 1080
        crop916.targetHeight = 1920
        crop916.transformMode = .cropToFill
        crop916.cropOffsetX = 0.25

        let verticalOut = work.appendingPathComponent("vertical_9_16.mp4")
        let vertRes = try await ffmpeg.execute(
            jobID: UUID(),
            source: movMeta,
            inputURL: movURL,
            outputURL: verticalOut,
            settings: crop916,
            capabilities: caps
        ) { _ in }
        #expect(vertRes.outputWidth == 1080)
        #expect(vertRes.outputHeight == 1920)

        // Blurred padding from vertical -> 16:9
        let vertMeta = try await probe.inspect(url: verticalOut)
        var blur169 = CompressionSettings()
        blur169.videoCodec = .h264
        blur169.encoderSpeed = .ultrafast
        blur169.preserveOriginalResolution = false
        blur169.aspectRatioPreset = .ratio16x9
        blur169.targetWidth = 1280
        blur169.targetHeight = 720
        blur169.transformMode = .fitWithPadding
        blur169.paddingStyle = .blurred

        let blurOut = work.appendingPathComponent("blur_16_9.mp4")
        let blurRes = try await ffmpeg.execute(
            jobID: UUID(),
            source: vertMeta,
            inputURL: verticalOut,
            outputURL: blurOut,
            settings: blur169,
            capabilities: caps
        ) { _ in }
        #expect(blurRes.outputWidth == 1280)
        #expect(blurRes.outputHeight == 720)

        // 5. Video without audio + 4K resolution check + Target size 2-pass
        let silent4K = work.appendingPathComponent("silent_4k.mp4")
        try Self.runFFmpegFixture([
            "-f", "lavfi", "-i", "testsrc2=size=3840x2160:rate=24:duration=1",
            "-c:v", "libx264", "-preset", "ultrafast", "-crf", "28",
            silent4K.path
        ])
        let silentMeta = try await probe.inspect(url: silent4K)
        #expect(silentMeta.hasAudio == false)
        #expect(silentMeta.displayWidth == 3840)

        var squareSilent = CompressionSettings()
        squareSilent.videoCodec = .h264
        squareSilent.encoderSpeed = .ultrafast
        squareSilent.preserveOriginalResolution = false
        squareSilent.aspectRatioPreset = .ratio1x1
        squareSilent.targetWidth = 1080
        squareSilent.targetHeight = 1080
        squareSilent.transformMode = .fitWithPadding
        squareSilent.paddingStyle = .black

        let squareOut = work.appendingPathComponent("square_silent.mp4")
        let sqRes = try await ffmpeg.execute(
            jobID: UUID(),
            source: silentMeta,
            inputURL: silent4K,
            outputURL: squareOut,
            settings: squareSilent,
            capabilities: caps
        ) { _ in }
        #expect(sqRes.outputWidth == 1080)
        #expect(sqRes.outputHeight == 1080)

        // 6. VideoToolbox Hardware Accelerated H.265
        var vtSettings = CompressionSettings()
        vtSettings.videoCodec = .h265
        vtSettings.processingMode = .fasterEncoding
        vtSettings.preset = .balanced
        let vtOut = work.appendingPathComponent("videotoolbox_hevc.mp4")
        let vtRes = try await ffmpeg.execute(
            jobID: UUID(),
            source: movMeta,
            inputURL: movURL,
            outputURL: vtOut,
            settings: vtSettings,
            capabilities: caps
        ) { _ in }
        #expect(vtRes.outputWidth == 1920)
        #expect(vtRes.outputCodec == "HEVC")

        // 7. Corrupt video file handling
        let corruptURL = work.appendingPathComponent("corrupt.mp4")
        try Data("not a real mp4 file header garbage bytes".utf8).write(to: corruptURL)
        do {
            _ = try await probe.inspect(url: corruptURL)
            Issue.record("Expected corrupt video file to throw JobError")
        } catch is JobError {
            // Expected friendly error
        }

        // 8. Frame extraction & Vision Smart Crop integration
        let thumbService = VideoMetadataService()
        let importedMKV = try await thumbService.importVideo(at: mkvURL)
        #expect(importedMKV.thumbnailURL != nil)
        let frame = await VideoPreviewService.extractFrame(for: importedMKV, at: 0.5)
        #expect(frame != nil)
        if let frame {
            _ = await VideoPreviewService.detectSmartCropOffset(in: frame, targetAspectRatio: 9.0 / 16.0)
        }

        // 9. Target file size 2-pass libx264 + Segment Trim
        var targetTrim = CompressionSettings()
        targetTrim.videoCodec = .h264
        targetTrim.encoderSpeed = .ultrafast
        targetTrim.useTargetFileSize = true
        targetTrim.targetFileSizeMB = 0.5
        targetTrim.trimEnabled = true
        targetTrim.trimStartSeconds = 0.2
        targetTrim.trimEndSeconds = 1.4
        let trimmedOut = work.appendingPathComponent("trimmed_2pass.mp4")
        let trimmedRes = try await ffmpeg.execute(
            jobID: UUID(),
            source: movMeta,
            inputURL: movURL,
            outputURL: trimmedOut,
            settings: targetTrim,
            capabilities: caps
        ) { _ in }
        let trimmedMeta = try await probe.inspect(url: trimmedOut)
        #expect(trimmedMeta.duration >= 0.8 && trimmedMeta.duration <= 1.5)
        #expect(trimmedRes.outputSizeBytes > 0)

        // 10. WEBM conversion (VP9 + Opus)
        var webmSettings = CompressionSettings()
        webmSettings.container = .webm
        webmSettings.videoCodec = .vp9
        webmSettings.audioCodec = .opus
        let webmOut = work.appendingPathComponent("converted.webm")
        let webmRes = try await ffmpeg.execute(
            jobID: UUID(),
            source: aviMeta,
            inputURL: aviURL,
            outputURL: webmOut,
            settings: webmSettings,
            capabilities: caps
        ) { _ in }
        #expect(webmRes.outputFormat == "WEBM")

        // 11. Real VFR video handling
        let vfrURL = work.appendingPathComponent("vfr_sample.mp4")
        try Self.runFFmpegFixture([
            "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=2",
            "-vf", "mpdecimate,setpts=N/FRAME_RATE/TB",
            "-fps_mode", "vfr",
            "-c:v", "libx264", "-preset", "ultrafast",
            vfrURL.path
        ])
        let vfrMeta = try await probe.inspect(url: vfrURL)
        let vfrOut = work.appendingPathComponent("vfr_compressed.mp4")
        var vfrSettings = CompressionSettings()
        vfrSettings.videoCodec = .h264
        vfrSettings.encoderSpeed = .ultrafast
        let vfrRes = try await ffmpeg.execute(
            jobID: UUID(),
            source: vfrMeta,
            inputURL: vfrURL,
            outputURL: vfrOut,
            settings: vfrSettings,
            capabilities: caps
        ) { _ in }
        #expect(vfrRes.outputWidth == 640)
    }

    @Test("Batch queue processes multiple jobs respecting concurrency limit")
    @MainActor
    func testBatchQueueExecution() async throws {
        let work = try Self.makeTestWorkspace()
        defer { try? FileManager.default.removeItem(at: work) }

        let clip1 = work.appendingPathComponent("batch1.mp4")
        let clip2 = work.appendingPathComponent("batch2.mp4")
        try Self.runFFmpegFixture(["-f", "lavfi", "-i", "testsrc2=size=640x360:rate=24:duration=1", "-c:v", "libx264", "-preset", "ultrafast", clip1.path])
        try Self.runFFmpegFixture(["-f", "lavfi", "-i", "testsrc2=size=640x360:rate=24:duration=1", "-c:v", "libx264", "-preset", "ultrafast", clip2.path])

        let metaService = VideoMetadataService()
        let v1 = try await metaService.importVideo(at: clip1)
        let v2 = try await metaService.importVideo(at: clip2)

        let outDir = work.appendingPathComponent("Exports", isDirectory: true)
        let exportSettings = ExportSettings(outputDirectoryPath: outDir.path, autoRevealInFinder: false, sendCompletionNotification: false)

        var settings = CompressionSettings()
        settings.videoCodec = .h264
        settings.encoderSpeed = .ultrafast

        let persistence = PersistenceService(storageDirectory: work)
        let vm = ProcessingViewModel(persistence: persistence)
        vm.capabilities = await FFmpegBinaryLocator.detectCapabilities()
        vm.maxConcurrentJobs = 1

        var recorded: [JobHistoryEntry] = []
        vm.onHistoryEntryRecorded = { recorded.append($0) }

        vm.addVideosToQueue([v1, v2], settings: settings, exportSettings: exportSettings)
        #expect(vm.jobs.count == 2)
        vm.startQueue()

        // Wait up to 20s for both jobs to complete
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline && vm.completedJobsCount < 2 && vm.failedJobsCount == 0 {
            try await Task.sleep(for: .milliseconds(100))
        }

        #expect(vm.completedJobsCount == 2)
        #expect(vm.failedJobsCount == 0)
        #expect(recorded.count == 2)
    }

    @Test("PrimeState Gaming brand logo asset and social handle URLs are valid")
    @MainActor
    func testBrandLogoAndSocialHandles() {
        let logoURL = BrandResources.locateLogoURL()
        #expect(logoURL != nil)
        let image = BrandResources.loadLogoImage()
        #expect(image != nil)
        #expect((image?.size.width ?? 0) > 100)
        #expect((image?.size.height ?? 0) > 100)

        let expectedURLs: [SocialPlatform: String] = [
            .youtube: "https://www.youtube.com/@PrimeStateGaming",
            .instagram: "https://instagram.com/primestategaming",
            .kick: "https://kick.com/primestategaming",
            .facebook: "https://facebook.com/PrimeStateGaming",
            .whatsapp: "https://whatsapp.com/channel/0029VbDygaTDzgT8BnXqpz34"
        ]

        #expect(SocialPlatform.allCases.count == expectedURLs.count)
        for (platform, expected) in expectedURLs {
            #expect(platform.urlString == expected)
            #expect(platform.url.absoluteString == expected)
            #expect(!platform.title.isEmpty)
            #expect(!platform.helpText.isEmpty)
        }
    }
}
