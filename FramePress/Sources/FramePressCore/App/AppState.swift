import AppKit
import Foundation
import Observation

@Observable
@MainActor
public final class AppState {
    public var selectedSection: NavigationSection = .compress
    public var capabilities: FFmpegCapabilities = .empty
    public var preferences: AppPreferences {
        didSet {
            persistence.savePreferences(preferences)
        }
    }

    public var compressionSettings: CompressionSettings
    public var exportSettings: ExportSettings
    public var importedVideos: [VideoFile] = []
    public var selectedVideoID: UUID?
    public var recentFileURLs: [URL] = []
    public var historyEntries: [JobHistoryEntry] = []

    public var isImporting: Bool = false
    public var importError: JobError?
    public var activeProcessingSheetPresented: Bool = false
    public var isProcessingMinimized: Bool = false
    public var statusBannerMessage: String?

    public let persistence: PersistenceService
    public let metadataService: VideoMetadataService
    public let processingVM: ProcessingViewModel

    private var activeSecurityScopedOutputURL: URL?

    public var selectedVideo: VideoFile? {
        guard let id = selectedVideoID else { return importedVideos.first }
        return importedVideos.first { $0.id == id } ?? importedVideos.first
    }

    public var currentEstimate: CompressionEstimate? {
        guard let video = selectedVideo else { return nil }
        return CompressionEstimator.estimate(for: video.metadata, settings: compressionSettings)
    }

    public var liveCommandPreview: String {
        guard let video = selectedVideo else {
            return "Import a video to preview the generated FFmpeg command."
        }
        let previewOut = exportSettings.outputDirectoryURL
            .appendingPathComponent("output.\(compressionSettings.container.fileExtension)")
        do {
            let plan = try FFmpegCommandBuilder.buildCommand(
                source: video.metadata,
                inputURL: video.url,
                outputURL: previewOut,
                settings: compressionSettings,
                capabilities: capabilities
            )
            return plan.shellDisplayCommand()
        } catch let err as JobError {
            return "# \(err.title): \(err.userMessage)"
        } catch {
            return "# \(error.localizedDescription)"
        }
    }

    public init(
        persistence: PersistenceService = PersistenceService(),
        metadataService: VideoMetadataService = VideoMetadataService()
    ) {
        self.persistence = persistence
        self.metadataService = metadataService

        let loadedPrefs = persistence.loadPreferences()
        self.preferences = loadedPrefs
        self.compressionSettings = loadedPrefs.makeInitialCompressionSettings()
        self.exportSettings = loadedPrefs.exportSettings
        self.historyEntries = persistence.loadHistory()
        self.recentFileURLs = persistence.loadRecentFilePaths()
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }

        self.processingVM = ProcessingViewModel(persistence: persistence)
        self.processingVM.maxConcurrentJobs = loadedPrefs.maxConcurrentJobs

        if let bookmark = loadedPrefs.exportSettings.outputFolderBookmarkData,
           let bookmarkedURL = FileManagerService.resolveSecurityScopedBookmark(bookmark) {
            if bookmarkedURL.startAccessingSecurityScopedResource() {
                self.activeSecurityScopedOutputURL = bookmarkedURL
                self.exportSettings.outputDirectoryPath = bookmarkedURL.path
            }
        }

        self.processingVM.onHistoryEntryRecorded = { [weak self] entry in
            self?.recordHistoryEntry(entry)
        }
    }

    public func bootstrap() async {
        let caps = await FFmpegBinaryLocator.detectCapabilities()
        self.capabilities = caps
        self.processingVM.capabilities = caps
        FileManagerService.cleanupTemporaryFiles(in: exportSettings.outputDirectoryURL)
        NotificationService.requestAuthorizationIfNeeded()

        // Ensure chosen default codec is supported by bundled FFmpeg
        if !caps.availableEncoders.isEmpty && !caps.isCodecAvailableAtAll(compressionSettings.videoCodec) {
            compressionSettings.videoCodec = .h264
        }
    }

    public func importURLs(_ urls: [URL], enqueueImmediatelyInBatch: Bool = false) async {
        guard !urls.isEmpty else { return }
        isImporting = true
        importError = nil

        var expandedURLs: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                expandedURLs.append(contentsOf: FileManagerService.scanFolderForVideos(url))
            } else if SupportedVideoFormat.isSupported(url: url) {
                expandedURLs.append(url)
            } else {
                importError = JobError(
                    title: "Unsupported File Format",
                    userMessage: "“\(url.lastPathComponent)” is not a supported video container.",
                    technicalDetails: "Extension: \(url.pathExtension)",
                    suggestion: "Supported formats: MP4, MOV, MKV, AVI, WEBM, M4V, FLV, WMV, MPEG, MPG, TS, MTS, M2TS, 3GP, GIF."
                )
            }
        }

        var newlyImported: [VideoFile] = []
        for url in expandedURLs {
            if let existing = importedVideos.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
                selectedVideoID = existing.id
                newlyImported.append(existing)
                continue
            }
            do {
                let video = try await metadataService.importVideo(at: url)
                importedVideos.append(video)
                newlyImported.append(video)
                selectedVideoID = video.id
                addRecentFile(url)
            } catch let err as JobError {
                importError = err
            } catch {
                importError = JobError(
                    title: "Import Failed",
                    userMessage: "Could not read “\(url.lastPathComponent)”.",
                    technicalDetails: error.localizedDescription
                )
            }
        }

        if let first = newlyImported.first {
            // Reset trim bounds cleanly when switching primary video
            compressionSettings.trimEnabled = false
            compressionSettings.trimStartSeconds = 0
            compressionSettings.trimEndSeconds = first.metadata.duration
            if compressionSettings.preserveOriginalResolution && compressionSettings.aspectRatioPreset == .original {
                compressionSettings.targetWidth = first.metadata.displayWidth
                compressionSettings.targetHeight = first.metadata.displayHeight
            }
        }

        if enqueueImmediatelyInBatch || newlyImported.count > 1 {
            if newlyImported.count > 1 {
                selectedSection = .batch
                processingVM.addVideosToQueue(
                    newlyImported,
                    settings: compressionSettings,
                    exportSettings: exportSettings
                )
            }
        }

        isImporting = false
    }

    public func openFilesPanel(allowMultiple: Bool = true) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = allowMultiple
        panel.allowedContentTypes = SupportedVideoFormat.allowedContentTypes
        panel.prompt = "Import Video"
        panel.message = "Select one or more video files to inspect, compress, convert, or resize."

        if panel.runModal() == .OK {
            let urls = panel.urls
            Task { await importURLs(urls) }
        }
    }

    public func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Import Folder"
        panel.message = "Scan a folder for supported video files and add them to the batch queue."

        if panel.runModal() == .OK, let folder = panel.url {
            Task { await importURLs([folder], enqueueImmediatelyInBatch: true) }
        }
    }

    public func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Output Folder"
        panel.directoryURL = exportSettings.outputDirectoryURL

        if panel.runModal() == .OK, let folder = panel.url {
            activeSecurityScopedOutputURL?.stopAccessingSecurityScopedResource()
            activeSecurityScopedOutputURL = folder
            _ = folder.startAccessingSecurityScopedResource()

            exportSettings.outputDirectoryPath = folder.path
            exportSettings.outputFolderBookmarkData = FileManagerService.createSecurityScopedBookmark(for: folder)
            preferences.exportSettings = exportSettings
        }
    }

    public func startSingleExport() {
        guard let video = selectedVideo else { return }
        isProcessingMinimized = false
        activeProcessingSheetPresented = true
        processingVM.maxConcurrentJobs = preferences.maxConcurrentJobs
        processingVM.startSingleVideo(
            video,
            settings: compressionSettings,
            exportSettings: exportSettings
        )
    }

    public func addSelectedVideoToBatch() {
        guard let video = selectedVideo else { return }
        processingVM.addVideosToQueue([video], settings: compressionSettings, exportSettings: exportSettings)
        selectedSection = .batch
    }

    public func applySmartSubjectCrop(at time: TimeInterval) async {
        guard let video = selectedVideo else { return }
        let dims = compressionSettings.resolvedDimensions(for: video.metadata)
        let targetRatio = Double(dims.width) / Double(max(dims.height, 1))
        guard let frame = await VideoPreviewService.extractFrame(for: video, at: time, maxWidth: 720) else {
            return
        }
        if let offsets = await VideoPreviewService.detectSmartCropOffset(in: frame, targetAspectRatio: targetRatio) {
            compressionSettings.cropOffsetX = offsets.offsetX
            compressionSettings.cropOffsetY = offsets.offsetY
            statusBannerMessage = "Smart Crop centered on detected subject."
        } else {
            statusBannerMessage = "No distinct subject detected; kept current crop position."
        }
    }

    public func repeatHistoryEntry(_ entry: JobHistoryEntry) {
        let url = URL(fileURLWithPath: entry.originalFilePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            importError = JobError(
                title: "Source File Missing",
                userMessage: "The original file “\(entry.originalFileName)” is no longer at its previous location.",
                technicalDetails: entry.originalFilePath
            )
            return
        }
        compressionSettings = entry.settings
        selectedSection = .compress
        Task { await importURLs([url]) }
    }

    public func removeHistoryEntry(_ id: UUID) {
        historyEntries.removeAll { $0.id == id }
        persistence.saveHistory(historyEntries)
    }

    public func clearHistory() {
        historyEntries.removeAll()
        persistence.saveHistory(historyEntries)
    }

    public func shutdownCleanly() async {
        await processingVM.shutdownCleanly()
        activeSecurityScopedOutputURL?.stopAccessingSecurityScopedResource()
    }

    private func recordHistoryEntry(_ entry: JobHistoryEntry) {
        historyEntries.insert(entry, at: 0)
        if historyEntries.count > 200 {
            historyEntries = Array(historyEntries.prefix(200))
        }
        persistence.saveHistory(historyEntries)
    }

    private func addRecentFile(_ url: URL) {
        var paths = recentFileURLs.map(\.path).filter { $0 != url.path }
        paths.insert(url.path, at: 0)
        if paths.count > 10 { paths = Array(paths.prefix(10)) }
        recentFileURLs = paths.map { URL(fileURLWithPath: $0) }
        persistence.saveRecentFilePaths(paths)
    }
}
