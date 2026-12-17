import Darwin
import Foundation

public actor FFmpegService {
    private struct ActiveProcess {
        let process: Process
        let tempOutputURL: URL
        var isPaused: Bool = false
        var isCancelled: Bool = false
    }

    private var activeProcesses: [UUID: ActiveProcess] = [:]
    private let ffprobeService = FFprobeService()

    public init() {}

    public func execute(
        jobID: UUID,
        source: VideoMetadata,
        inputURL: URL,
        outputURL: URL,
        settings: CompressionSettings,
        capabilities: FFmpegCapabilities,
        onProgress: @escaping @Sendable (EncodingProgress) -> Void
    ) async throws -> JobResult {
        guard let binaries = FFmpegBinaryLocator.locate() else {
            throw JobError(
                title: "FFmpeg Engine Missing",
                userMessage: "The internal FFmpeg binary could not be found.",
                technicalDetails: "FFmpegBinaryLocator.locate() returned nil."
            )
        }

        // Pre-flight checks
        let estimate = CompressionEstimator.estimate(for: source, settings: settings)
        try FileManagerService.ensureDirectoryExists(outputURL.deletingLastPathComponent())
        try FileManagerService.checkAvailableDiskSpace(
            at: outputURL.deletingLastPathComponent(),
            requiredBytes: estimate.estimatedOutputSizeBytes
        )

        let tempOutputURL = FileManagerService.makeTemporaryOutputURL(nextTo: outputURL)
        let passLogPrefix = FileManager.default.temporaryDirectory
            .appendingPathComponent("framepress_pass_\(jobID.uuidString)")

        let plan = try FFmpegCommandBuilder.buildCommand(
            source: source,
            inputURL: inputURL,
            outputURL: tempOutputURL,
            settings: settings,
            capabilities: capabilities,
            passLogPrefix: passLogPrefix
        )

        let startDate = Date()
        defer {
            cleanupTempFiles(tempOutputURL: tempOutputURL, passLogPrefix: passLogPrefix)
        }

        if let pass1 = plan.passOneArguments {
            try await runSinglePass(
                jobID: jobID,
                executable: binaries.ffmpegURL,
                arguments: pass1,
                tempOutputURL: tempOutputURL,
                totalDuration: plan.effectiveDuration,
                currentPass: 1,
                totalPasses: 2,
                overallStartDate: startDate,
                onProgress: onProgress
            )
        }

        try await runSinglePass(
            jobID: jobID,
            executable: binaries.ffmpegURL,
            arguments: plan.arguments,
            tempOutputURL: tempOutputURL,
            totalDuration: plan.effectiveDuration,
            currentPass: plan.totalPasses,
            totalPasses: plan.totalPasses,
            overallStartDate: startDate,
            onProgress: onProgress
        )

        // Verify temporary output file with FFprobe before promoting it
        guard FileManager.default.fileExists(atPath: tempOutputURL.path) else {
            throw JobError(
                title: "Output Missing",
                userMessage: "FFmpeg finished without creating the output video.",
                technicalDetails: "Expected temp file: \(tempOutputURL.path)"
            )
        }

        let outputMetadata: VideoMetadata
        do {
            outputMetadata = try await ffprobeService.inspect(url: tempOutputURL)
        } catch {
            throw JobError(
                title: "Output Verification Failed",
                userMessage: "The compressed file failed integrity verification and was discarded.",
                technicalDetails: error.localizedDescription
            )
        }

        // Move temp output atomically into final destination
        do {
            if FileManager.default.fileExists(atPath: outputURL.path) {
                throw JobError(
                    title: "Output File Already Exists",
                    userMessage: "“\(outputURL.lastPathComponent)” already exists at the destination.",
                    technicalDetails: outputURL.path
                )
            }
            try FileManager.default.moveItem(at: tempOutputURL, to: outputURL)
        } catch let jobErr as JobError {
            throw jobErr
        } catch {
            throw JobError(
                title: "Could Not Save Output File",
                userMessage: "Encoding succeeded, but moving the finished file to “\(outputURL.lastPathComponent)” failed.",
                technicalDetails: error.localizedDescription
            )
        }

        let processingDuration = Date().timeIntervalSince(startDate)
        return JobResult(
            outputPath: outputURL.path,
            originalSizeBytes: source.fileSize,
            outputSizeBytes: outputMetadata.fileSize,
            outputWidth: outputMetadata.displayWidth,
            outputHeight: outputMetadata.displayHeight,
            outputFormat: settings.container.rawValue,
            outputCodec: outputMetadata.videoCodec.uppercased(),
            processingDuration: processingDuration
        )
    }

    public func pause(jobID: UUID) {
        guard var entry = activeProcesses[jobID], entry.process.isRunning, !entry.isPaused else { return }
        kill(entry.process.processIdentifier, SIGSTOP)
        entry.isPaused = true
        activeProcesses[jobID] = entry
    }

    public func resume(jobID: UUID) {
        guard var entry = activeProcesses[jobID], entry.process.isRunning, entry.isPaused else { return }
        kill(entry.process.processIdentifier, SIGCONT)
        entry.isPaused = false
        activeProcesses[jobID] = entry
    }

    public func cancel(jobID: UUID) {
        guard var entry = activeProcesses[jobID] else { return }
        entry.isCancelled = true
        activeProcesses[jobID] = entry
        if entry.isPaused {
            kill(entry.process.processIdentifier, SIGCONT)
        }
        if entry.process.isRunning {
            entry.process.terminate()
        }
    }

    public func cancelAllAndCleanup() {
        for (id, entry) in activeProcesses {
            if entry.isPaused {
                kill(entry.process.processIdentifier, SIGCONT)
            }
            if entry.process.isRunning {
                entry.process.terminate()
            }
            try? FileManager.default.removeItem(at: entry.tempOutputURL)
            activeProcesses.removeValue(forKey: id)
        }
    }

    private func wasCancelled(jobID: UUID) -> Bool {
        activeProcesses[jobID]?.isCancelled ?? false
    }

    private func registerProcess(jobID: UUID, process: Process, tempOutputURL: URL) {
        activeProcesses[jobID] = ActiveProcess(process: process, tempOutputURL: tempOutputURL)
    }

    private func unregisterProcess(jobID: UUID) {
        activeProcesses.removeValue(forKey: jobID)
    }

    private func runSinglePass(
        jobID: UUID,
        executable: URL,
        arguments: [String],
        tempOutputURL: URL,
        totalDuration: TimeInterval,
        currentPass: Int,
        totalPasses: Int,
        overallStartDate: Date,
        onProgress: @escaping @Sendable (EncodingProgress) -> Void
    ) async throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        registerProcess(jobID: jobID, process: process, tempOutputURL: tempOutputURL)

        let stderrCollector = StderrCollector()
        let progressParser = ProgressParser(
            totalDuration: max(totalDuration, 0.1),
            currentPass: currentPass,
            totalPasses: totalPasses,
            tempOutputURL: tempOutputURL,
            overallStartDate: overallStartDate,
            onProgress: onProgress
        )

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty {
                progressParser.consume(data: data)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty {
                stderrCollector.append(data: data)
            }
        }

        do {
            try process.run()
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            unregisterProcess(jobID: jobID)
            throw JobError(
                title: "Failed to Start FFmpeg",
                userMessage: "FramePress could not launch the video encoder.",
                technicalDetails: error.localizedDescription
            )
        }

        let exitStatus: Int32 = await withCheckedContinuation { continuation in
            process.terminationHandler = { proc in
                continuation.resume(returning: proc.terminationStatus)
            }
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = nil
        stderrPipe.fileHandleForReading.readabilityHandler = nil

        // Drain any trailing bytes
        let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        if !remainingOut.isEmpty {
            progressParser.consume(data: remainingOut)
        }
        let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        if !remainingErr.isEmpty {
            stderrCollector.append(data: remainingErr)
        }

        let cancelled = wasCancelled(jobID: jobID)
        unregisterProcess(jobID: jobID)

        if cancelled {
            throw JobError(
                title: "Cancelled",
                userMessage: "Encoding was cancelled by the user.",
                technicalDetails: "Process terminated via user request."
            )
        }

        guard exitStatus == 0 else {
            let stderrText = stderrCollector.text
            throw mapFFmpegFailure(exitCode: exitStatus, stderr: stderrText, command: arguments)
        }
    }

    private func cleanupTempFiles(tempOutputURL: URL, passLogPrefix: URL) {
        try? FileManager.default.removeItem(at: tempOutputURL)
        let dir = passLogPrefix.deletingLastPathComponent()
        let prefix = passLogPrefix.lastPathComponent
        if let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent.hasPrefix(prefix) {
                try? FileManager.default.removeItem(at: item)
            }
        }
    }

    private func mapFFmpegFailure(exitCode: Int32, stderr: String, command: [String]) -> JobError {
        let lower = stderr.lowercased()
        let cmdString = (["ffmpeg"] + command).joined(separator: " ")
        let details = "Exit code: \(exitCode)\nCommand: \(cmdString)\n\n\(stderr)"

        if lower.contains("no space left on device") {
            return JobError(
                title: "Disk Full",
                userMessage: "Ran out of disk space while writing the output video.",
                technicalDetails: details,
                suggestion: "Free up space on your destination drive and retry."
            )
        }
        if lower.contains("permission denied") || lower.contains("operation not permitted") {
            return JobError(
                title: "Permission Denied",
                userMessage: "macOS prevented reading the input or writing to the selected output folder.",
                technicalDetails: details,
                suggestion: "Re-select your output folder in Settings or Export."
            )
        }
        if lower.contains("unknown encoder") || lower.contains("encoder") && lower.contains("not found") {
            return JobError(
                title: "Encoder Unavailable",
                userMessage: "The selected video or audio encoder is not supported by this FFmpeg build.",
                technicalDetails: details,
                suggestion: "Try switching to H.264 or H.265."
            )
        }
        if lower.contains("width not divisible by 2") || lower.contains("height not divisible by 2") {
            return JobError(
                title: "Invalid Video Dimensions",
                userMessage: "The target width and height must be even numbers for this codec.",
                technicalDetails: details
            )
        }
        if lower.contains("invalid data") || lower.contains("error while decoding") {
            return JobError(
                title: "Corrupt Source Stream",
                userMessage: "The source video contains damaged frames or headers that prevented encoding.",
                technicalDetails: details
            )
        }
        return JobError(
            title: "Encoding Failed",
            userMessage: "FFmpeg encountered an error while processing this video (exit code \(exitCode)).",
            technicalDetails: details,
            suggestion: "Inspect technical details or try Balanced H.264 Software mode."
        )
    }
}

private final class StderrCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private let maxBytes = 64_000

    func append(data: Data) {
        lock.lock()
        defer { lock.unlock() }
        buffer.append(data)
        if buffer.count > maxBytes {
            buffer = buffer.suffix(maxBytes)
        }
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(data: buffer, encoding: .utf8) ?? ""
    }
}

private final class ProgressParser: @unchecked Sendable {
    private let lock = NSLock()
    private var lineBuffer = ""
    private var currentKV: [String: String] = [:]

    private let totalDuration: TimeInterval
    private let currentPass: Int
    private let totalPasses: Int
    private let tempOutputURL: URL
    private let overallStartDate: Date
    private let onProgress: @Sendable (EncodingProgress) -> Void

    init(
        totalDuration: TimeInterval,
        currentPass: Int,
        totalPasses: Int,
        tempOutputURL: URL,
        overallStartDate: Date,
        onProgress: @escaping @Sendable (EncodingProgress) -> Void
    ) {
        self.totalDuration = totalDuration
        self.currentPass = currentPass
        self.totalPasses = totalPasses
        self.tempOutputURL = tempOutputURL
        self.overallStartDate = overallStartDate
        self.onProgress = onProgress
    }

    func consume(data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        lock.lock()
        lineBuffer.append(text)
        var completedLines: [String] = []
        while let range = lineBuffer.range(of: "\n") {
            let line = String(lineBuffer[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            lineBuffer.removeSubrange(..<range.upperBound)
            if !line.isEmpty {
                completedLines.append(line)
            }
        }
        lock.unlock()

        for line in completedLines {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)

            lock.lock()
            currentKV[key] = value
            let snapshot = key == "progress" ? currentKV : nil
            lock.unlock()

            if let snapshot {
                emit(from: snapshot, isEnd: value == "end")
            }
        }
    }

    private func emit(from kv: [String: String], isEnd: Bool) {
        let outTimeUs = Double(kv["out_time_us"] ?? kv["out_time_ms"] ?? "0") ?? 0
        let processed = max(0, outTimeUs / 1_000_000.0)
        var passFraction = min(max(processed / totalDuration, 0.0), 1.0)
        if isEnd { passFraction = 1.0 }

        let overallFraction: Double
        if totalPasses == 2 {
            overallFraction = currentPass == 1 ? passFraction * 0.45 : 0.45 + passFraction * 0.55
        } else {
            overallFraction = passFraction
        }

        let speedStr = kv["speed"] ?? "—"
        let bitrateStr = kv["bitrate"] ?? "—"
        let reportedSize = Int64(kv["total_size"] ?? "0") ?? 0
        let diskSize = (try? FileManager.default.attributesOfItem(atPath: tempOutputURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        let outputBytes = max(reportedSize, diskSize)

        let elapsed = Date().timeIntervalSince(overallStartDate)
        let eta: TimeInterval?
        if overallFraction > 0.02 && overallFraction < 1.0 {
            let totalEst = elapsed / overallFraction
            eta = max(totalEst - elapsed, 0)
        } else if isEnd && currentPass == totalPasses {
            eta = 0
        } else {
            eta = nil
        }

        onProgress(EncodingProgress(
            fractionCompleted: overallFraction,
            processedDuration: processed,
            totalDuration: totalDuration,
            speed: speedStr == "N/A" ? "—" : speedStr,
            bitrateText: bitrateStr == "N/A" ? "—" : bitrateStr,
            outputSizeBytes: outputBytes,
            elapsedSeconds: elapsed,
            estimatedRemainingSeconds: eta,
            currentPass: currentPass,
            totalPasses: totalPasses
        ))
    }
}
