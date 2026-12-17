import SwiftUI

public struct ConversionView: View {
    @Bindable public var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let video = appState.selectedVideo {
                    VideoInfoCard(
                        video: video,
                        estimate: appState.currentEstimate,
                        onReplace: { appState.openFilesPanel(allowMultiple: true) },
                        onBrowseFolder: { appState.openFolderPanel() }
                    )

                    StudioCard {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeaderView(
                                "Target Container Format",
                                subtitle: "Convert MKV, AVI, MOV, FLV, WMV, WEBM or MP4 cleanly with optional lossless stream copy.",
                                systemImage: "arrow.triangle.2.circlepath"
                            )

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                                ForEach(OutputContainer.allCases) { container in
                                    containerCard(container, source: video.metadata)
                                }
                            }
                        }
                    }

                    HStack(alignment: .top, spacing: 16) {
                        StudioCard {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionHeaderView("Video Stream Handling", systemImage: "film")

                                let copySupported = isStreamCopyLikelyCompatible(
                                    sourceCodec: video.metadata.videoCodec,
                                    container: appState.compressionSettings.container
                                )

                                if copySupported && !appState.compressionSettings.hasTransformFilters {
                                    HStack(spacing: 8) {
                                        Image(systemName: "checkmark.seal.fill")
                                            .foregroundStyle(StudioTheme.success)
                                        Text("Source codec (\(video.metadata.videoCodec.uppercased())) can be remuxed directly into \(appState.compressionSettings.container.rawValue) using Stream Copy without quality loss.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Picker("Video Codec", selection: $appState.compressionSettings.videoCodec) {
                                    ForEach(appState.compressionSettings.container.supportedVideoCodecs) { codec in
                                        Text(codec.rawValue).tag(codec)
                                    }
                                }

                                if appState.compressionSettings.videoCodec != .copy {
                                    Picker("Quality Preset", selection: $appState.compressionSettings.preset) {
                                        ForEach(CompressionPreset.allCases) { preset in
                                            Text(preset.rawValue).tag(preset)
                                        }
                                    }
                                    Picker("Processing Mode", selection: $appState.compressionSettings.processingMode) {
                                        ForEach(ProcessingMode.allCases) { mode in
                                            Text(mode.rawValue).tag(mode)
                                        }
                                    }
                                }
                            }
                        }

                        StudioCard {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionHeaderView("Audio, Subtitles & Metadata", systemImage: "captions.bubble")

                                Picker("Audio Codec", selection: $appState.compressionSettings.audioCodec) {
                                    ForEach(appState.compressionSettings.container.supportedAudioCodecs) { audio in
                                        Text(audio.rawValue).tag(audio)
                                    }
                                }

                                if appState.compressionSettings.audioCodec.usesBitrate {
                                    Picker("Audio Bitrate", selection: $appState.compressionSettings.audioBitrateKbps) {
                                        ForEach([96, 128, 192, 256, 320], id: \.self) { kbps in
                                            Text("\(kbps) kbps").tag(kbps)
                                        }
                                    }
                                }

                                Toggle("Preserve Metadata Tags", isOn: $appState.compressionSettings.preserveMetadata)
                                Toggle("Preserve Subtitle Tracks", isOn: $appState.compressionSettings.preserveSubtitles)

                                if video.metadata.hasSubtitles {
                                    Text("Detected \(video.metadata.subtitleStreams.count) subtitle stream(s): " +
                                         video.metadata.subtitleStreams.map { $0.codecName.uppercased() }.joined(separator: ", "))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    EstimationAndExportBar(appState: appState, video: video, primaryButtonTitle: "Convert Video")
                } else {
                    VideoImportHeroView(appState: appState)
                }
            }
            .padding(22)
        }
    }

    @ViewBuilder
    private func containerCard(_ container: OutputContainer, source: VideoMetadata) -> some View {
        let selected = appState.compressionSettings.container == container
        let canCopy = isStreamCopyLikelyCompatible(sourceCodec: source.videoCodec, container: container)

        Button {
            appState.compressionSettings.container = container
            if !appState.compressionSettings.videoCodec.isCompatible(with: container) {
                appState.compressionSettings.videoCodec = container.supportedVideoCodecs.first ?? .h264
            }
            if !container.supportedAudioCodecs.contains(appState.compressionSettings.audioCodec) {
                appState.compressionSettings.audioCodec = container.defaultAudioCodec
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(container.rawValue)
                        .font(.title3.weight(.bold))
                    Spacer()
                    if canCopy {
                        Text("Remux Ready")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(StudioTheme.success.opacity(0.18)))
                            .foregroundStyle(StudioTheme.success)
                    }
                }
                Text(containerDescription(container))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? StudioTheme.accent.opacity(0.14) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? StudioTheme.accent : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func containerDescription(_ container: OutputContainer) -> String {
        switch container {
        case .mp4: return "Universal compatibility across Apple, web & mobile"
        case .mov: return "Apple QuickTime & Final Cut Pro / ProRes"
        case .mkv: return "Flexible open container for multi-track audio & subs"
        case .webm: return "Web-ready VP9 / AV1 with Opus audio"
        }
    }

    private func isStreamCopyLikelyCompatible(sourceCodec: String, container: OutputContainer) -> Bool {
        let c = sourceCodec.lowercased()
        switch container {
        case .mp4: return ["h264", "hevc", "h265", "mpeg4", "av1"].contains(c)
        case .mov: return ["h264", "hevc", "h265", "prores"].contains(c)
        case .mkv: return true
        case .webm: return ["vp9", "vp8", "av1"].contains(c)
        }
    }
}
