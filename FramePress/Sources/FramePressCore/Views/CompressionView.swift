import SwiftUI

public struct CompressionView: View {
    @Bindable public var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let err = appState.importError {
                    JobErrorBanner(error: err) {
                        appState.importError = nil
                    }
                }

                if let video = appState.selectedVideo {
                    VideoInfoCard(
                        video: video,
                        estimate: appState.currentEstimate,
                        onReplace: { appState.openFilesPanel(allowMultiple: true) },
                        onBrowseFolder: { appState.openFolderPanel() }
                    )

                    VideoPreviewPlayerView(
                        video: video,
                        settings: $appState.compressionSettings,
                        showCropControls: false,
                        showTrimControls: true
                    )

                    // Intelligent Compression Presets
                    StudioCard {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeaderView(
                                "Compression Preset",
                                subtitle: "Original resolution (\(video.metadata.formattedResolution)), frame rate, and aspect ratio are preserved by default.",
                                systemImage: "slider.horizontal.3"
                            )

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 10)], spacing: 10) {
                                ForEach(CompressionPreset.allCases) { preset in
                                    presetTile(preset)
                                }
                            }

                            if appState.compressionSettings.videoCodec.supportsCRF && !appState.compressionSettings.useTargetFileSize {
                                HStack(spacing: 14) {
                                    Text("CRF Quality:")
                                        .font(.subheadline.weight(.medium))
                                    Slider(
                                        value: Binding(
                                            get: { Double(appState.compressionSettings.effectiveCRF) },
                                            set: { newVal in
                                                appState.compressionSettings.preset = .custom
                                                appState.compressionSettings.customCRF = Int(newVal.rounded())
                                            }
                                        ),
                                        in: Double(appState.compressionSettings.videoCodec.crfRange.lowerBound)...Double(appState.compressionSettings.videoCodec.crfRange.upperBound),
                                        step: 1
                                    )
                                    .tint(StudioTheme.accent)

                                    Text("CRF \(appState.compressionSettings.effectiveCRF)")
                                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                        .frame(width: 72, alignment: .trailing)
                                }
                                Text("Lower CRF = higher visual quality & larger file. Recommended: H.264 18–26, HEVC 20–30.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    // Encoder, Apple Silicon Mode & Target Size
                    HStack(alignment: .top, spacing: 16) {
                        StudioCard {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionHeaderView("Encoder & Container", systemImage: "cpu")

                                Picker("Output Format", selection: $appState.compressionSettings.container) {
                                    ForEach(OutputContainer.allCases) { container in
                                        Text(container.rawValue).tag(container)
                                    }
                                }
                                .onChange(of: appState.compressionSettings.container) { _, newContainer in
                                    if !appState.compressionSettings.videoCodec.isCompatible(with: newContainer) {
                                        appState.compressionSettings.videoCodec = newContainer.supportedVideoCodecs.first ?? .h264
                                    }
                                    if !newContainer.supportedAudioCodecs.contains(appState.compressionSettings.audioCodec) {
                                        appState.compressionSettings.audioCodec = newContainer.defaultAudioCodec
                                    }
                                }

                                Picker("Video Codec", selection: $appState.compressionSettings.videoCodec) {
                                    ForEach(appState.compressionSettings.container.supportedVideoCodecs) { codec in
                                        let available = appState.capabilities.availableEncoders.isEmpty || appState.capabilities.isCodecAvailableAtAll(codec)
                                        Text(available ? codec.rawValue : "\(codec.rawValue) (Unavailable)")
                                            .tag(codec)
                                    }
                                }

                                if appState.compressionSettings.videoCodec == .prores {
                                    Picker("ProRes Profile", selection: $appState.compressionSettings.proresProfile) {
                                        ForEach(ProResProfile.allCases) { prof in
                                            Text(prof.rawValue).tag(prof)
                                        }
                                    }
                                }

                                Picker("Processing Mode", selection: $appState.compressionSettings.processingMode) {
                                    ForEach(ProcessingMode.allCases) { mode in
                                        Text(mode.rawValue).tag(mode)
                                    }
                                }

                                Text(appState.compressionSettings.processingMode.explanation)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)

                                if appState.compressionSettings.processingMode == .maximumQuality && appState.compressionSettings.videoCodec.supportsCRF {
                                    Picker("Encoding Speed", selection: $appState.compressionSettings.encoderSpeed) {
                                        ForEach(EncoderSpeed.allCases) { spd in
                                            Text(spd.displayName).tag(spd)
                                        }
                                    }
                                }
                            }
                        }

                        StudioCard {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionHeaderView("Target Size, Audio & Streams", systemImage: "waveform")

                                Toggle("Target File Size (MB)", isOn: $appState.compressionSettings.useTargetFileSize)
                                    .toggleStyle(.switch)

                                if appState.compressionSettings.useTargetFileSize {
                                    HStack {
                                        Text("Target Size:")
                                            .font(.subheadline)
                                        TextField(
                                            "MB",
                                            value: $appState.compressionSettings.targetFileSizeMB,
                                            format: .number.precision(.fractionLength(0...1))
                                        )
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 90)
                                        Text("MB")
                                            .foregroundStyle(.secondary)
                                    }
                                    Text("Calculates optimal video bitrate from duration, audio bitrate, and container overhead (2-pass for H.264/HEVC software).")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Divider().opacity(0.4)

                                Picker("Audio", selection: $appState.compressionSettings.audioCodec) {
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

                                Picker("Frame Rate", selection: $appState.compressionSettings.frameRate) {
                                    ForEach(FrameRateOption.allCases) { fps in
                                        Text(fps.rawValue).tag(fps)
                                    }
                                }

                                HStack(spacing: 16) {
                                    Toggle("Preserve Metadata", isOn: $appState.compressionSettings.preserveMetadata)
                                    Toggle("Preserve Subtitles", isOn: $appState.compressionSettings.preserveSubtitles)
                                }
                                .font(.caption)
                            }
                        }
                    }

                    EstimationAndExportBar(appState: appState, video: video, primaryButtonTitle: "Compress Video")
                } else {
                    VideoImportHeroView(appState: appState)
                }
            }
            .padding(22)
        }
    }

    @ViewBuilder
    private func presetTile(_ preset: CompressionPreset) -> some View {
        let isSelected = appState.compressionSettings.preset == preset
        Button {
            appState.compressionSettings.preset = preset
            appState.compressionSettings.useTargetFileSize = false
            if preset != .custom {
                appState.compressionSettings.customCRF = preset.defaultCRF(for: appState.compressionSettings.videoCodec)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(preset.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    if preset != .custom && appState.compressionSettings.videoCodec.supportsCRF {
                        Text("CRF \(preset.defaultCRF(for: appState.compressionSettings.videoCodec))")
                            .font(.caption2.monospaced().weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(isSelected ? StudioTheme.accent.opacity(0.25) : Color.primary.opacity(0.08)))
                            .foregroundStyle(isSelected ? StudioTheme.accent : .secondary)
                    }
                }
                Text(preset.description)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? StudioTheme.accent.opacity(0.14) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isSelected ? StudioTheme.accent : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}
