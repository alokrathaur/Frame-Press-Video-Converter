import SwiftUI

public struct EstimationAndExportBar: View {
    @Bindable public var appState: AppState
    public let video: VideoFile
    public var primaryButtonTitle: String

    public init(
        appState: AppState,
        video: VideoFile,
        primaryButtonTitle: String = "Compress Video"
    ) {
        self.appState = appState
        self.video = video
        self.primaryButtonTitle = primaryButtonTitle
    }

    public var body: some View {
        let estimate = CompressionEstimator.estimate(for: video.metadata, settings: appState.compressionSettings)

        StudioCard(padding: 16) {
            VStack(spacing: 14) {
                // Estimation Grid
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Estimated Output")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(estimate.formattedEstimatedSize)
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .foregroundStyle(StudioTheme.accent)
                            if estimate.estimatedCompressionPercentage > 0 {
                                Text("-\(String(format: "%.0f%%", estimate.estimatedCompressionPercentage))")
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(StudioTheme.success.opacity(0.18)))
                                    .foregroundStyle(StudioTheme.success)
                            }
                        }
                        Text("Estimate only — actual output size depends on motion, grain, and source bitrate.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    Spacer()

                    HStack(spacing: 10) {
                        MetricPill(label: "Original", value: estimate.formattedOriginalSize)
                        MetricPill(
                            label: "Est. Savings",
                            value: estimate.formattedEstimatedSavings,
                            tint: estimate.estimatedSavingsBytes >= 0 ? StudioTheme.success : StudioTheme.warning
                        )
                        MetricPill(label: "Codec", value: appState.compressionSettings.videoCodec.shortLabel)
                        MetricPill(label: "Preset", value: appState.compressionSettings.preset.rawValue)
                        MetricPill(label: "Resolution", value: estimate.formattedResolution)
                    }
                }

                if let note = estimate.note {
                    HStack(spacing: 8) {
                        Image(systemName: estimate.isWarning ? "exclamationmark.circle.fill" : "info.circle.fill")
                            .foregroundStyle(estimate.isWarning ? StudioTheme.warning : StudioTheme.accent)
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }

                Divider().opacity(0.4)

                // Destination & CTA Row
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Export Folder")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            Image(systemName: "folder")
                                .foregroundStyle(.secondary)
                            Text(appState.exportSettings.outputDirectoryPath)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button("Choose…") {
                                appState.chooseOutputDirectory()
                            }
                            .controlSize(.small)
                        }
                    }

                    Spacer()

                    TextField("Custom filename (optional)", text: $appState.exportSettings.customFilename)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 210)

                    Button {
                        appState.addSelectedVideoToBatch()
                    } label: {
                        Label("Add to Batch", systemImage: "plus.square.on.square")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Button {
                        appState.startSingleExport()
                    } label: {
                        Label(primaryButtonTitle, systemImage: "bolt.fill")
                            .padding(.horizontal, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(StudioTheme.accent)
                    .controlSize(.large)
                    .keyboardShortcut("r", modifiers: .command)
                }
            }
        }
    }
}
