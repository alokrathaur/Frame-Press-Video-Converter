import SwiftUI

public struct BatchQueueView: View {
    @Bindable public var appState: AppState
    @State private var isDropTargeted = false
    @State private var editingJobID: UUID?

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let vm = appState.processingVM

        VStack(spacing: 16) {
            // Top Controls & Summary Card
            StudioCard(padding: 16) {
                VStack(spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Batch Processing Queue")
                                .font(.title3.weight(.semibold))
                            Text("Concurrency defaults to 1 simultaneous encode for optimal memory efficiency on 8 GB Apple Silicon Macs.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()

                        HStack(spacing: 8) {
                            Button {
                                appState.openFilesPanel(allowMultiple: true)
                            } label: {
                                Label("Add Files", systemImage: "plus")
                            }
                            .buttonStyle(.bordered)

                            Button {
                                appState.openFolderPanel()
                            } label: {
                                Label("Add Folder", systemImage: "folder.badge.plus")
                            }
                            .buttonStyle(.bordered)

                            Button {
                                vm.applyPresetToAllQueued(appState.compressionSettings)
                            } label: {
                                Label("Apply Current Preset to Queued", systemImage: "wand.and.stars")
                            }
                            .buttonStyle(.bordered)
                            .disabled(vm.queuedJobsCount == 0)
                        }
                    }

                    // Queue Progress Bar & Metrics
                    if !vm.jobs.isEmpty {
                        VStack(spacing: 8) {
                            HStack {
                                ProgressView(value: vm.overallProgress)
                                    .tint(StudioTheme.accent)
                                Text("\(Int((vm.overallProgress * 100).rounded()))%")
                                    .font(.system(.caption, design: .monospaced).weight(.bold))
                                    .frame(width: 42, alignment: .trailing)
                            }

                            HStack(spacing: 12) {
                                MetricPill(label: "Queued", value: "\(vm.queuedJobsCount)")
                                MetricPill(label: "Active", value: "\(vm.activeJobsCount)", tint: StudioTheme.accent)
                                MetricPill(label: "Completed", value: "\(vm.completedJobsCount)", tint: StudioTheme.success)
                                if vm.failedJobsCount > 0 {
                                    MetricPill(label: "Failed", value: "\(vm.failedJobsCount)", tint: StudioTheme.danger)
                                }
                                MetricPill(label: "Speed", value: vm.activeSpeedSummary)
                                MetricPill(
                                    label: "Est. Remaining",
                                    value: vm.estimatedQueueRemainingSeconds.map(TimeFormatting.formatDuration) ?? "—"
                                )

                                Spacer()

                                Picker("Simultaneous Jobs", selection: Binding(
                                    get: { vm.maxConcurrentJobs },
                                    set: { val in
                                        vm.maxConcurrentJobs = val
                                        appState.preferences.maxConcurrentJobs = val
                                    }
                                )) {
                                    Text("1 (Recommended)").tag(1)
                                    Text("2").tag(2)
                                    Text("3").tag(3)
                                    Text("4").tag(4)
                                }
                                .frame(width: 195)
                            }
                        }
                    }

                    HStack {
                        if vm.queuedJobsCount > 0 && vm.activeJobsCount == 0 {
                            Button {
                                vm.startQueue()
                            } label: {
                                Label("Start Queue (\(vm.queuedJobsCount))", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(StudioTheme.accent)
                        } else if vm.activeJobsCount > 0 {
                            Button {
                                vm.cancelAllJobs()
                            } label: {
                                Label("Cancel All", systemImage: "stop.fill")
                            }
                            .buttonStyle(.bordered)
                            .tint(StudioTheme.danger)
                        }

                        if vm.jobs.contains(where: { $0.status.isTerminal }) {
                            Button("Clear Finished") {
                                vm.clearFinishedJobs()
                            }
                            .buttonStyle(.bordered)
                        }

                        Spacer()
                    }
                }
            }

            // Job List or Drop Placeholder
            if vm.jobs.isEmpty {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(isDropTargeted ? StudioTheme.accent.opacity(0.10) : Color.primary.opacity(0.025))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(
                                    isDropTargeted ? StudioTheme.accent : Color.primary.opacity(0.12),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])
                                )
                        )
                    VStack(spacing: 12) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 36))
                            .foregroundStyle(StudioTheme.accent)
                        Text("Drop multiple videos or folders here to build a batch queue")
                            .font(.headline)
                        Text("Each item can use the shared preset or its own custom compression & resize configuration.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(40)
                }
                .frame(maxHeight: .infinity)
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    Task {
                        let urls = await extractDroppedFileURLs(from: providers)
                        await appState.importURLs(urls, enqueueImmediatelyInBatch: true)
                    }
                    return true
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(vm.jobs) { job in
                            batchJobRow(job)
                        }
                    }
                }
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    Task {
                        let urls = await extractDroppedFileURLs(from: providers)
                        await appState.importURLs(urls, enqueueImmediatelyInBatch: true)
                    }
                    return true
                }
            }
        }
        .padding(22)
        .sheet(item: Binding(
            get: { editingJobID.flatMap { id in vm.jobs.first(where: { $0.id == id }) } },
            set: { editingJobID = $0?.id }
        )) { job in
            JobSettingsSheet(job: job) { updated in
                vm.updateJobSettings(job.id, settings: updated)
                editingJobID = nil
            } onCancel: {
                editingJobID = nil
            }
        }
    }

    @ViewBuilder
    private func batchJobRow(_ job: ProcessingJob) -> some View {
        let vm = appState.processingVM
        StudioCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    // Thumbnail
                    Group {
                        if let thumbURL = job.videoFile.thumbnailURL, let img = NSImage(contentsOf: thumbURL) {
                            Image(nsImage: img).resizable().scaledToFill()
                        } else {
                            Color.black.opacity(0.3)
                                .overlay(Image(systemName: "film").foregroundStyle(.secondary))
                        }
                    }
                    .frame(width: 74, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 7))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(job.videoFile.metadata.fileName)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            statusBadge(job.status)
                        }
                        Text("\(job.videoFile.metadata.formattedSize) • \(job.videoFile.metadata.formattedResolution) → \(job.settings.summaryDescription)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text("Output: \(job.outputURL.lastPathComponent)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }

                    Spacer()

                    // Action buttons
                    HStack(spacing: 6) {
                        if job.status == .queued {
                            Button("Customize") {
                                editingJobID = job.id
                            }
                            .controlSize(.small)
                        }
                        if job.status == .running {
                            Button {
                                vm.pauseJob(job.id)
                            } label: {
                                Image(systemName: "pause.fill")
                            }
                            .controlSize(.small)
                            .help("Pause")
                        } else if job.status == .paused {
                            Button {
                                vm.resumeJob(job.id)
                            } label: {
                                Image(systemName: "play.fill")
                            }
                            .controlSize(.small)
                            .help("Resume")
                        }

                        if job.status == .queued || job.status == .running || job.status == .paused {
                            Button {
                                vm.cancelJob(job.id)
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .controlSize(.small)
                            .help("Cancel Job")
                        }

                        if job.status == .failed || job.status == .cancelled {
                            Button("Retry") {
                                vm.retryJob(job.id)
                            }
                            .controlSize(.small)
                        }

                        if job.status == .completed, let result = job.result {
                            Text("-\(String(format: "%.0f%%", max(result.compressionPercentage, 0)))")
                                .font(.caption.monospaced().weight(.bold))
                                .foregroundStyle(StudioTheme.success)
                            Button("Reveal") {
                                FileManagerService.revealInFinder(result.outputURL)
                            }
                            .controlSize(.small)
                        }

                        if job.status.isTerminal {
                            Button {
                                vm.removeJob(job.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .controlSize(.small)
                            .buttonStyle(.borderless)
                        }
                    }
                }

                if job.status == .running || job.status == .paused {
                    HStack(spacing: 10) {
                        ProgressView(value: job.progress.fractionCompleted)
                            .tint(job.status == .paused ? StudioTheme.warning : StudioTheme.accent)
                        Text("\(Int((job.progress.fractionCompleted * 100).rounded()))%")
                            .font(.caption.monospaced())
                            .frame(width: 36, alignment: .trailing)
                        Text(job.progress.speed)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        if let eta = job.progress.estimatedRemainingSeconds {
                            Text("ETA \(TimeFormatting.formatDuration(eta))")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let err = job.error {
                    Text(err.userMessage)
                        .font(.caption)
                        .foregroundStyle(StudioTheme.danger)
                }
            }
        }
    }

    @ViewBuilder
    private func statusBadge(_ status: JobStatus) -> some View {
        let color: Color = {
            switch status {
            case .queued: return .secondary
            case .running: return StudioTheme.accent
            case .paused: return StudioTheme.warning
            case .completed: return StudioTheme.success
            case .failed: return StudioTheme.danger
            case .cancelled: return .secondary
            }
        }()
        Text(status.rawValue)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
            .foregroundStyle(color)
    }
}

private struct JobSettingsSheet: View {
    let job: ProcessingJob
    let onSave: (CompressionSettings) -> Void
    let onCancel: () -> Void

    @State private var settings: CompressionSettings

    init(job: ProcessingJob, onSave: @escaping (CompressionSettings) -> Void, onCancel: @escaping () -> Void) {
        self.job = job
        self.onSave = onSave
        self.onCancel = onCancel
        self._settings = State(initialValue: job.settings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Customize Job: \(job.videoFile.metadata.fileName)")
                .font(.headline)

            Form {
                Picker("Output Format", selection: $settings.container) {
                    ForEach(OutputContainer.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Video Codec", selection: $settings.videoCodec) {
                    ForEach(settings.container.supportedVideoCodecs) { Text($0.rawValue).tag($0) }
                }
                Picker("Preset", selection: $settings.preset) {
                    ForEach(CompressionPreset.allCases) { Text($0.rawValue).tag($0) }
                }
                if settings.videoCodec.supportsCRF {
                    Stepper("CRF: \(settings.effectiveCRF)", value: Binding(
                        get: { settings.effectiveCRF },
                        set: { settings.preset = .custom; settings.customCRF = $0 }
                    ), in: settings.videoCodec.crfRange)
                }
                Picker("Processing Mode", selection: $settings.processingMode) {
                    ForEach(ProcessingMode.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Aspect Ratio", selection: $settings.aspectRatioPreset) {
                    ForEach(AspectRatioPreset.allCases) { Text($0.rawValue).tag($0) }
                }
                .onChange(of: settings.aspectRatioPreset) { _, newRatio in
                    settings.preserveOriginalResolution = (newRatio == .original)
                    if let first = newRatio.resolutionPresets.first {
                        settings.targetWidth = first.width
                        settings.targetHeight = first.height
                    }
                }
                Picker("Audio", selection: $settings.audioCodec) {
                    ForEach(settings.container.supportedAudioCodecs) { Text($0.rawValue).tag($0) }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Save Job Settings") { onSave(settings) }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioTheme.accent)
            }
        }
        .padding(20)
        .frame(width: 460, height: 420)
    }
}
