import SwiftUI

public struct ProcessingView: View {
    @Bindable public var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let vm = appState.processingVM
        if let job = vm.focusedSingleJob {
            VStack(alignment: .leading, spacing: 18) {
                // Header with thumbnail + filenames
                HStack(spacing: 14) {
                    Group {
                        if let thumbURL = job.videoFile.thumbnailURL, let img = NSImage(contentsOf: thumbURL) {
                            Image(nsImage: img).resizable().scaledToFill()
                        } else {
                            Color.black.opacity(0.4)
                                .overlay(Image(systemName: "film").font(.title2).foregroundStyle(.secondary))
                        }
                    }
                    .frame(width: 96, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(job.videoFile.metadata.fileName)
                            .font(.headline)
                            .lineLimit(1)
                        Text("→ \(job.outputURL.lastPathComponent)")
                            .font(.subheadline)
                            .foregroundStyle(StudioTheme.accent)
                            .lineLimit(1)
                        Text(job.settings.summaryDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !job.status.isTerminal {
                        Button("Minimize") {
                            appState.isProcessingMinimized = true
                            appState.activeProcessingSheetPresented = false
                        }
                        .controlSize(.small)
                    }
                }

                Divider().opacity(0.4)

                if job.status == .completed, let result = job.result {
                    completedSummary(job: job, result: result)
                } else if let error = job.error {
                    JobErrorBanner(error: error)
                    HStack {
                        Spacer()
                        Button("Retry") {
                            vm.retryJob(job.id)
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Close") {
                            appState.activeProcessingSheetPresented = false
                        }
                    }
                } else {
                    liveProgressSection(job: job)
                }
            }
            .padding(24)
            .frame(width: 580)
        } else {
            VStack(spacing: 12) {
                Text("No Active Job")
                    .font(.headline)
                Button("Close") {
                    appState.activeProcessingSheetPresented = false
                }
            }
            .padding(24)
            .frame(width: 400)
        }
    }

    @ViewBuilder
    private func liveProgressSection(job: ProcessingJob) -> some View {
        let vm = appState.processingVM
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                ProgressView(value: job.progress.fractionCompleted)
                    .progressViewStyle(.linear)
                    .tint(job.status == .paused ? StudioTheme.warning : StudioTheme.accent)

                Text("\(Int((job.progress.fractionCompleted * 100).rounded()))%")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 56, alignment: .trailing)
            }

            if job.progress.totalPasses > 1 {
                Text("Pass \(job.progress.currentPass) of \(job.progress.totalPasses) (Target-Size Two-Pass Optimization)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(StudioTheme.accent)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                MetricPill(label: "Speed", value: job.progress.speed)
                MetricPill(label: "Elapsed", value: TimeFormatting.formatDuration(job.progress.elapsedSeconds))
                MetricPill(
                    label: "Remaining",
                    value: job.progress.estimatedRemainingSeconds.map(TimeFormatting.formatDuration) ?? "Calculating…"
                )
                MetricPill(
                    label: "Output So Far",
                    value: ByteCountFormatter.string(fromByteCount: job.progress.outputSizeBytes, countStyle: .file)
                )
            }

            HStack {
                if job.status == .running {
                    Button {
                        vm.pauseJob(job.id)
                    } label: {
                        Label("Pause", systemImage: "pause.fill")
                    }
                } else if job.status == .paused {
                    Button {
                        vm.resumeJob(job.id)
                    } label: {
                        Label("Resume", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioTheme.accent)
                }

                Spacer()

                Button(role: .destructive) {
                    vm.cancelJob(job.id)
                    appState.activeProcessingSheetPresented = false
                } label: {
                    Label("Cancel", systemImage: "xmark.circle")
                }
            }
        }
    }

    @ViewBuilder
    private func completedSummary(job: ProcessingJob, result: JobResult) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(StudioTheme.success)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Compression Complete")
                        .font(.title3.weight(.semibold))
                    Text("Output verified with FFprobe. Original file remains untouched.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                MetricPill(
                    label: "Original Size",
                    value: ByteCountFormatter.string(fromByteCount: result.originalSizeBytes, countStyle: .file)
                )
                MetricPill(
                    label: "Compressed Size",
                    value: ByteCountFormatter.string(fromByteCount: result.outputSizeBytes, countStyle: .file),
                    tint: StudioTheme.accent
                )
                MetricPill(
                    label: "Space Saved",
                    value: result.spaceSavedBytes >= 0
                        ? "\(ByteCountFormatter.string(fromByteCount: result.spaceSavedBytes, countStyle: .file)) (\(String(format: "%.0f%%", result.compressionPercentage)))"
                        : "0 MB",
                    tint: StudioTheme.success
                )
                MetricPill(label: "Output Resolution", value: "\(result.outputWidth) × \(result.outputHeight)")
                MetricPill(label: "Output Format", value: "\(result.outputFormat) • \(result.outputCodec)")
                MetricPill(label: "Processing Time", value: TimeFormatting.formatDuration(result.processingDuration))
            }

            HStack(spacing: 10) {
                Button {
                    FileManagerService.revealInFinder(result.outputURL)
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }

                Button {
                    FileManagerService.openVideoWithDefaultPlayer(result.outputURL)
                } label: {
                    Label("Play Output", systemImage: "play.circle")
                }

                Button {
                    FileManagerService.openFolderInFinder(result.outputURL.deletingLastPathComponent())
                } label: {
                    Label("Open Output Folder", systemImage: "arrow.up.right.square")
                }

                Spacer()

                Button("Compress Another") {
                    appState.activeProcessingSheetPresented = false
                    appState.openFilesPanel(allowMultiple: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioTheme.accent)

                Button("Done") {
                    appState.activeProcessingSheetPresented = false
                }
            }
        }
    }
}
