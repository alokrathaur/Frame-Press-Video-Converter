import SwiftUI
import UniformTypeIdentifiers

public struct VideoImportHeroView: View {
    @Bindable public var appState: AppState
    @State private var isDropTargeted = false

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        VStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        isDropTargeted
                            ? StudioTheme.accent.opacity(0.10)
                            : Color.primary.opacity(0.03)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(
                                isDropTargeted ? StudioTheme.accent : Color.primary.opacity(0.14),
                                style: StrokeStyle(lineWidth: isDropTargeted ? 2.5 : 1.5, dash: [8, 6])
                            )
                    )

                VStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(StudioTheme.accentGradient.opacity(0.18))
                            .frame(width: 72, height: 72)
                        Image(systemName: appState.isImporting ? "hourglass" : "film.stack")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(StudioTheme.accent)
                    }

                    VStack(spacing: 6) {
                        Text("Drop your videos here")
                            .font(.system(size: 24, weight: .semibold, design: .rounded))
                        Text("Compress, convert and resize videos without compromising quality.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    HStack(spacing: 12) {
                        Button {
                            appState.openFilesPanel(allowMultiple: true)
                        } label: {
                            Label("Browse Files", systemImage: "doc.badge.plus")
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(StudioTheme.accent)

                        Button {
                            appState.openFolderPanel()
                        } label: {
                            Label("Browse Folder", systemImage: "folder.badge.plus")
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.bordered)
                    }

                    Text("Supports MP4, MOV, MKV, AVI, WEBM, M4V, FLV, WMV, MPEG, TS, MTS, M2TS, 3GP, GIF • 100% Local Processing")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(36)
            }
            .frame(minHeight: 300)
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                Task {
                    let urls = await extractDroppedFileURLs(from: providers)
                    await appState.importURLs(urls)
                }
                return true
            }

            if !appState.recentFileURLs.isEmpty {
                StudioCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderView("Recent Files", systemImage: "clock")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(appState.recentFileURLs, id: \.path) { url in
                                    Button {
                                        Task { await appState.importURLs([url]) }
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: "play.rectangle.fill")
                                                .foregroundStyle(StudioTheme.accent)
                                            Text(url.lastPathComponent)
                                                .font(.caption.weight(.medium))
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8)
                                                .fill(Color.primary.opacity(0.06))
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

public struct VideoInfoCard: View {
    public let video: VideoFile
    public let estimate: CompressionEstimate?
    public var onReplace: () -> Void
    public var onBrowseFolder: () -> Void

    @State private var showFullMetadata = false

    public init(
        video: VideoFile,
        estimate: CompressionEstimate?,
        onReplace: @escaping () -> Void,
        onBrowseFolder: @escaping () -> Void
    ) {
        self.video = video
        self.estimate = estimate
        self.onReplace = onReplace
        self.onBrowseFolder = onBrowseFolder
    }

    public var body: some View {
        StudioCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    // Thumbnail
                    Group {
                        if let thumbURL = video.thumbnailURL, let img = NSImage(contentsOf: thumbURL) {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFill()
                        } else {
                            ZStack {
                                Color.black.opacity(0.35)
                                Image(systemName: "film")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(width: 112, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(video.metadata.fileName)
                                .font(.headline)
                                .lineLimit(1)
                            Spacer()
                            Button("Add / Change Video", action: onReplace)
                                .controlSize(.small)
                            Button("Folder", action: onBrowseFolder)
                                .controlSize(.small)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                MetricPill(label: "Original Size", value: video.metadata.formattedSize)
                                MetricPill(label: "Resolution", value: video.metadata.formattedResolution)
                                MetricPill(label: "Duration", value: video.metadata.formattedDuration)
                                MetricPill(
                                    label: "Format",
                                    value: "\(video.metadata.containerDisplayName) • \(video.metadata.videoCodec.uppercased())"
                                )
                                if let estimate {
                                    MetricPill(
                                        label: "Est. Output",
                                        value: estimate.formattedEstimatedSize,
                                        tint: StudioTheme.accent
                                    )
                                }
                            }
                        }
                    }
                }

                DisclosureGroup("Media Stream Inspector (FFprobe)", isExpanded: $showFullMetadata) {
                    VStack(alignment: .leading, spacing: 8) {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 10)], alignment: .leading, spacing: 8) {
                            metadataRow("Frame Rate", video.metadata.frameRateDisplay + (video.metadata.isVariableFrameRate ? " (VFR)" : ""))
                            metadataRow("Bitrate", video.metadata.formattedBitrate)
                            metadataRow("Aspect Ratio", video.metadata.aspectRatioDisplay)
                            metadataRow("Rotation", "\(video.metadata.rotation)°")
                            metadataRow("Pixel Format", video.metadata.pixelFormat ?? "Unknown")
                            metadataRow("Audio Tracks", "\(video.metadata.audioStreams.count)")
                            metadataRow("Subtitle Tracks", "\(video.metadata.subtitleStreams.count)")
                            if let audio = video.metadata.audioStreams.first {
                                metadataRow("Primary Audio", audio.displaySummary)
                            }
                        }

                        if !video.metadata.subtitleStreams.isEmpty {
                            Text("Subtitles: " + video.metadata.subtitleStreams.map(\.displaySummary).joined(separator: " | "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if !video.metadata.metadataTags.isEmpty {
                            let tagPairs = video.metadata.metadataTags
                                .sorted { $0.key < $1.key }
                                .prefix(6)
                                .map { "\($0.key): \($0.value)" }
                                .joined(separator: "  •  ")
                            Text("Metadata: \(tagPairs)")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            }
        }
    }

    private func metadataRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title + ":")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
    }
}
