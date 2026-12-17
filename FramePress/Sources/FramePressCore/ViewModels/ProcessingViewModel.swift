import Foundation
import Observation

@Observable
@MainActor
public final class ProcessingViewModel {
    public var jobs: [ProcessingJob] = []
    public var focusedSingleJobID: UUID?
    public var capabilities: FFmpegCapabilities = .empty
    public var maxConcurrentJobs: Int = 1
    public var isQueueRunning: Bool = false

    public var onHistoryEntryRecorded: ((JobHistoryEntry) -> Void)?

    private let ffmpegService = FFmpegService()
    private let persistence: PersistenceService
    private var runningTasks: [UUID: Task<Void, Never>] = [:]
    private var currentExportSettingsByJob: [UUID: ExportSettings] = [:]

    public init(persistence: PersistenceService = PersistenceService()) {
        self.persistence = persistence
    }

    public var focusedSingleJob: ProcessingJob? {
        if let id = focusedSingleJobID, let found = jobs.first(where: { $0.id == id }) {
            return found
        }
        return jobs.first(where: { $0.status == .running || $0.status == .paused }) ?? jobs.first
    }

    public var activeJobsCount: Int {
        jobs.filter { $0.status == .running || $0.status == .paused }.count
    }

    public var queuedJobsCount: Int {
        jobs.filter { $0.status == .queued }.count
    }

    public var completedJobsCount: Int {
        jobs.filter { $0.status == .completed }.count
    }

    public var failedJobsCount: Int {
        jobs.filter { $0.status == .failed }.count
    }

    public var overallProgress: Double {
        let relevant = jobs.filter { $0.status != .cancelled }
        guard !relevant.isEmpty else { return 0 }
        let sum = relevant.reduce(0.0) { acc, job in
            switch job.status {
            case .completed: return acc + 1.0
            case .running, .paused: return acc + job.progress.fractionCompleted
            default: return acc
            }
        }
        return min(max(sum / Double(relevant.count), 0), 1)
    }

    public var activeSpeedSummary: String {
        jobs.first(where: { $0.status == .running })?.progress.speed ?? "—"
    }

    public var estimatedQueueRemainingSeconds: TimeInterval? {
        let running = jobs.filter { $0.status == .running }
        guard let active = running.first, let eta = active.progress.estimatedRemainingSeconds else {
            return nil
        }
        let queuedCount = queuedJobsCount
        if queuedCount == 0 { return eta }
        // Rough estimate scaling by queued items
        let activeFraction = max(active.progress.fractionCompleted, 0.05)
        let estPerJob = active.progress.elapsedSeconds / activeFraction
        return eta + (Double(queuedCount) * estPerJob) / Double(max(maxConcurrentJobs, 1))
    }

    public func startSingleVideo(
        _ video: VideoFile,
        settings: CompressionSettings,
        exportSettings: ExportSettings
    ) {
        let job = createJob(for: video, settings: settings, exportSettings: exportSettings, isSingleFile: true)
        jobs.insert(job, at: 0)
        focusedSingleJobID = job.id
        currentExportSettingsByJob[job.id] = exportSettings
        startQueue()
    }

    public func addVideosToQueue(
        _ videos: [VideoFile],
        settings: CompressionSettings,
        exportSettings: ExportSettings
    ) {
        for video in videos {
            let job = createJob(for: video, settings: settings, exportSettings: exportSettings, isSingleFile: false)
            jobs.append(job)
            currentExportSettingsByJob[job.id] = exportSettings
        }
    }

    public func startQueue() {
        isQueueRunning = true
        scheduleNextJobs()
    }

    public func applyPresetToAllQueued(_ settings: CompressionSettings) {
        for index in jobs.indices where jobs[index].status == .queued {
            jobs[index].settings = settings
            if let exportSettings = currentExportSettingsByJob[jobs[index].id],
               let newOut = try? FileManagerService.resolveOutputURL(
                    for: jobs[index].videoFile.url,
                    container: settings.container,
                    exportSettings: exportSettings,
                    isSingleFileExport: false
               ) {
                jobs[index].outputURL = newOut
            }
        }
    }

    public func updateJobSettings(_ jobID: UUID, settings: CompressionSettings) {
        guard let index = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[index].status == .queued else { return }
        jobs[index].settings = settings
        if let exportSettings = currentExportSettingsByJob[jobID],
           let newOut = try? FileManagerService.resolveOutputURL(
                for: jobs[index].videoFile.url,
                container: settings.container,
                exportSettings: exportSettings,
                isSingleFileExport: false
           ) {
            jobs[index].outputURL = newOut
        }
    }

    public func pauseJob(_ jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[idx].status == .running else { return }
        jobs[idx].status = .paused
        Task { await ffmpegService.pause(jobID: jobID) }
    }

    public func resumeJob(_ jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[idx].status == .paused else { return }
        jobs[idx].status = .running
        Task { await ffmpegService.resume(jobID: jobID) }
    }

    public func cancelJob(_ jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        let status = jobs[idx].status
        if status == .queued {
            jobs[idx].status = .cancelled
            jobs[idx].completedAt = Date()
        } else if status == .running || status == .paused {
            jobs[idx].status = .cancelled
            jobs[idx].completedAt = Date()
            Task { await ffmpegService.cancel(jobID: jobID) }
        }
    }

    public func cancelAllJobs() {
        for idx in jobs.indices {
            if jobs[idx].status == .queued || jobs[idx].status == .running || jobs[idx].status == .paused {
                let id = jobs[idx].id
                jobs[idx].status = .cancelled
                jobs[idx].completedAt = Date()
                if runningTasks[id] != nil {
                    Task { await ffmpegService.cancel(jobID: id) }
                }
            }
        }
        isQueueRunning = false
    }

    public func retryJob(_ jobID: UUID) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[idx].status == .failed || jobs[idx].status == .cancelled else { return }
        let exportSettings = currentExportSettingsByJob[jobID] ?? ExportSettings()
        if let resolved = try? FileManagerService.resolveOutputURL(
            for: jobs[idx].videoFile.url,
            container: jobs[idx].settings.container,
            exportSettings: exportSettings,
            isSingleFileExport: false
        ) {
            jobs[idx].outputURL = resolved
        }
        jobs[idx].status = .queued
        jobs[idx].error = nil
        jobs[idx].result = nil
        jobs[idx].progress = EncodingProgress(totalDuration: jobs[idx].settings.effectiveDuration(for: jobs[idx].videoFile.metadata))
        startQueue()
    }

    public func removeJob(_ jobID: UUID) {
        if let idx = jobs.firstIndex(where: { $0.id == jobID }),
           jobs[idx].status == .running || jobs[idx].status == .paused {
            cancelJob(jobID)
        }
        jobs.removeAll { $0.id == jobID }
        currentExportSettingsByJob.removeValue(forKey: jobID)
    }

    public func clearFinishedJobs() {
        jobs.removeAll { $0.status.isTerminal }
    }

    public func shutdownCleanly() async {
        await ffmpegService.cancelAllAndCleanup()
        for task in runningTasks.values {
            task.cancel()
        }
        runningTasks.removeAll()
    }

    private func createJob(
        for video: VideoFile,
        settings: CompressionSettings,
        exportSettings: ExportSettings,
        isSingleFile: Bool
    ) -> ProcessingJob {
        let resolvedOut: URL
        var preflightError: JobError? = nil
        do {
            resolvedOut = try FileManagerService.resolveOutputURL(
                for: video.url,
                container: settings.container,
                exportSettings: exportSettings,
                isSingleFileExport: isSingleFile
            )
        } catch let err as JobError {
            resolvedOut = exportSettings.outputDirectoryURL
                .appendingPathComponent("\(video.url.deletingPathExtension().lastPathComponent)_compressed.\(settings.container.fileExtension)")
            preflightError = err
        } catch {
            resolvedOut = exportSettings.outputDirectoryURL
                .appendingPathComponent("\(video.url.deletingPathExtension().lastPathComponent)_compressed.\(settings.container.fileExtension)")
        }

        // Prevent duplicate output paths across already queued/running jobs in the batch
        var uniqueOut = resolvedOut
        var suffixCounter = 2
        let existingPaths = Set(jobs.filter { !$0.status.isTerminal }.map { $0.outputURL.standardizedFileURL })
        while existingPaths.contains(uniqueOut.standardizedFileURL) && suffixCounter < 5000 {
            let base = resolvedOut.deletingPathExtension().lastPathComponent
            let ext = resolvedOut.pathExtension
            uniqueOut = resolvedOut.deletingLastPathComponent().appendingPathComponent("\(base) (\(suffixCounter)).\(ext)")
            suffixCounter += 1
        }

        let cmdPreview = (try? FFmpegCommandBuilder.buildCommand(
            source: video.metadata,
            inputURL: video.url,
            outputURL: uniqueOut,
            settings: settings,
            capabilities: capabilities
        ).shellDisplayCommand()) ?? ""

        return ProcessingJob(
            videoFile: video,
            settings: settings,
            outputURL: uniqueOut,
            status: preflightError == nil ? .queued : .failed,
            progress: EncodingProgress(totalDuration: settings.effectiveDuration(for: video.metadata)),
            error: preflightError,
            commandPreview: cmdPreview
        )
    }

    private func scheduleNextJobs() {
        let limit = max(maxConcurrentJobs, 1)
        let currentlyActive = jobs.filter { $0.status == .running || $0.status == .paused }.count
        let slotsAvailable = max(0, limit - currentlyActive)

        guard slotsAvailable > 0 else { return }

        let queuedIndices = jobs.indices.filter { jobs[$0].status == .queued }
        if queuedIndices.isEmpty && currentlyActive == 0 {
            isQueueRunning = false
            return
        }

        for idx in queuedIndices.prefix(slotsAvailable) {
            startJob(at: idx)
        }
    }

    private func startJob(at index: Int) {
        let job = jobs[index]
        jobs[index].status = .running
        jobs[index].startedAt = Date()

        let jobID = job.id
        let caps = capabilities
        let exportSettings = currentExportSettingsByJob[jobID] ?? ExportSettings()

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await ffmpegService.execute(
                    jobID: jobID,
                    source: job.videoFile.metadata,
                    inputURL: job.videoFile.url,
                    outputURL: job.outputURL,
                    settings: job.settings,
                    capabilities: caps
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.updateProgress(jobID: jobID, progress: progress)
                    }
                }

                await MainActor.run {
                    self.markJobCompleted(jobID: jobID, result: result, exportSettings: exportSettings)
                }
            } catch let jobErr as JobError {
                await MainActor.run {
                    self.markJobFailed(jobID: jobID, error: jobErr)
                }
            } catch {
                await MainActor.run {
                    self.markJobFailed(jobID: jobID, error: JobError(
                        title: "Processing Error",
                        userMessage: error.localizedDescription,
                        technicalDetails: String(describing: error)
                    ))
                }
            }
        }
        runningTasks[jobID] = task
    }

    private func updateProgress(jobID: UUID, progress: EncodingProgress) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[idx].status == .running else { return }
        jobs[idx].progress = progress
    }

    private func markJobCompleted(jobID: UUID, result: JobResult, exportSettings: ExportSettings) {
        runningTasks.removeValue(forKey: jobID)
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }

        jobs[idx].status = .completed
        jobs[idx].completedAt = Date()
        jobs[idx].result = result
        jobs[idx].progress.fractionCompleted = 1.0
        jobs[idx].progress.outputSizeBytes = result.outputSizeBytes
        jobs[idx].progress.estimatedRemainingSeconds = 0

        let job = jobs[idx]
        let entry = JobHistoryEntry(
            originalFileName: job.videoFile.metadata.fileName,
            originalFilePath: job.videoFile.url.path,
            originalSizeBytes: job.videoFile.metadata.fileSize,
            outputFileName: result.outputURL.lastPathComponent,
            outputFilePath: result.outputPath,
            outputSizeBytes: result.outputSizeBytes,
            date: Date(),
            settingsSummary: job.settings.summaryDescription,
            settings: job.settings,
            processingDuration: result.processingDuration,
            status: .completed
        )
        onHistoryEntryRecorded?(entry)

        if exportSettings.autoRevealInFinder {
            FileManagerService.revealInFinder(result.outputURL)
        }
        if exportSettings.sendCompletionNotification {
            NotificationService.notifyJobCompleted(
                fileName: result.outputURL.lastPathComponent,
                savedPercentage: result.compressionPercentage
            )
        }

        scheduleNextJobs()
    }

    private func markJobFailed(jobID: UUID, error: JobError) {
        runningTasks.removeValue(forKey: jobID)
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }) else { return }

        let wasAlreadyCancelled = jobs[idx].status == .cancelled || error.title == "Cancelled"
        jobs[idx].status = wasAlreadyCancelled ? .cancelled : .failed
        jobs[idx].completedAt = Date()
        if !wasAlreadyCancelled {
            jobs[idx].error = error
            let job = jobs[idx]
            let entry = JobHistoryEntry(
                originalFileName: job.videoFile.metadata.fileName,
                originalFilePath: job.videoFile.url.path,
                originalSizeBytes: job.videoFile.metadata.fileSize,
                outputFileName: job.outputURL.lastPathComponent,
                outputFilePath: job.outputURL.path,
                outputSizeBytes: 0,
                date: Date(),
                settingsSummary: job.settings.summaryDescription,
                settings: job.settings,
                processingDuration: Date().timeIntervalSince(job.startedAt ?? job.createdAt),
                status: .failed,
                errorMessage: error.userMessage
            )
            onHistoryEntryRecorded?(entry)
        }

        scheduleNextJobs()
    }
}
