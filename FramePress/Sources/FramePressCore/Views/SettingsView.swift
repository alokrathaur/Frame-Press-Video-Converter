import AppKit
import SwiftUI

public struct SettingsView: View {
    @Bindable public var appState: AppState
    @State private var customArgsValidationError: String?
    @State private var copiedCommand = false

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Brand & Community Social Links
                CommunityBrandCard()

                // Engine & Hardware Diagnostics
                StudioCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderView(
                            "Local Processing Engine",
                            subtitle: "All video processing runs offline on this Mac with zero cloud uploads.",
                            systemImage: "cpu.fill"
                        )

                        HStack(spacing: 10) {
                            MetricPill(
                                label: "FFmpeg Engine",
                                value: appState.capabilities.isBundledBinary ? "Bundled Self-Contained" : "Local Binary",
                                tint: StudioTheme.success
                            )
                            MetricPill(
                                label: "VideoToolbox",
                                value: appState.capabilities.supportsVideoToolbox ? "Apple Silicon Ready" : "Software Only",
                                tint: appState.capabilities.supportsVideoToolbox ? StudioTheme.accent : .secondary
                            )
                            MetricPill(
                                label: "Encoders",
                                value: "\(appState.capabilities.availableEncoders.count) Detected"
                            )
                        }

                        Text(appState.capabilities.ffmpegVersion)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }

                // Default Encoding Preferences
                StudioCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderView("Default Encoding & Export", systemImage: "slider.horizontal.below.rectangle")

                        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 12) {
                            GridRow {
                                Text("Default Output Format")
                                Picker("", selection: $appState.preferences.defaultContainer) {
                                    ForEach(OutputContainer.allCases) { Text($0.rawValue).tag($0) }
                                }
                                .labelsHidden()
                                .frame(width: 220)
                            }
                            GridRow {
                                Text("Default Video Codec")
                                Picker("", selection: $appState.preferences.defaultVideoCodec) {
                                    ForEach(appState.preferences.defaultContainer.supportedVideoCodecs) { Text($0.rawValue).tag($0) }
                                }
                                .labelsHidden()
                                .frame(width: 220)
                            }
                            GridRow {
                                Text("Default Quality Preset")
                                Picker("", selection: $appState.preferences.defaultPreset) {
                                    ForEach(CompressionPreset.allCases) { Text($0.rawValue).tag($0) }
                                }
                                .labelsHidden()
                                .frame(width: 220)
                            }
                            GridRow {
                                Text("Hardware Acceleration")
                                Picker("", selection: $appState.preferences.defaultProcessingMode) {
                                    ForEach(ProcessingMode.allCases) { Text($0.rawValue).tag($0) }
                                }
                                .labelsHidden()
                                .frame(width: 260)
                            }
                            GridRow {
                                Text("Default Aspect Ratio")
                                Picker("", selection: $appState.preferences.defaultAspectRatio) {
                                    ForEach(AspectRatioPreset.allCases) { Text($0.rawValue).tag($0) }
                                }
                                .labelsHidden()
                                .frame(width: 220)
                            }
                            GridRow {
                                Text("Default Audio Codec")
                                Picker("", selection: $appState.preferences.defaultAudioCodec) {
                                    ForEach(AudioCodecOption.allCases) { Text($0.rawValue).tag($0) }
                                }
                                .labelsHidden()
                                .frame(width: 220)
                            }
                            GridRow {
                                Text("Default Audio Bitrate")
                                Picker("", selection: $appState.preferences.defaultAudioBitrateKbps) {
                                    ForEach([96, 128, 192, 256, 320], id: \.self) { Text("\($0) kbps").tag($0) }
                                }
                                .labelsHidden()
                                .frame(width: 220)
                            }
                            GridRow {
                                Text("Maximum Simultaneous Jobs")
                                Picker("", selection: $appState.preferences.maxConcurrentJobs) {
                                    Text("1 (Recommended for 8 GB Macs)").tag(1)
                                    Text("2").tag(2)
                                    Text("3").tag(3)
                                    Text("4").tag(4)
                                }
                                .labelsHidden()
                                .frame(width: 260)
                                .onChange(of: appState.preferences.maxConcurrentJobs) { _, newVal in
                                    appState.processingVM.maxConcurrentJobs = newVal
                                }
                            }
                            GridRow {
                                Text("Appearance")
                                Picker("", selection: $appState.preferences.appearance) {
                                    ForEach(AppAppearancePreference.allCases) { Text($0.rawValue).tag($0) }
                                }
                                .labelsHidden()
                                .frame(width: 220)
                            }
                        }

                        Divider().opacity(0.4)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Default Output Folder")
                                    .font(.subheadline.weight(.medium))
                                Text(appState.exportSettings.outputDirectoryPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Change Folder…") {
                                appState.chooseOutputDirectory()
                            }
                            Button("Reset to Movies/VideoCompressor") {
                                appState.exportSettings.outputDirectoryPath = ExportSettings.defaultOutputDirectory.path
                                appState.exportSettings.outputFolderBookmarkData = nil
                                appState.preferences.exportSettings = appState.exportSettings
                            }
                        }

                        Divider().opacity(0.4)

                        HStack(spacing: 24) {
                            Toggle("Preserve Metadata by Default", isOn: $appState.preferences.preserveMetadata)
                            Toggle("Preserve Subtitles by Default", isOn: $appState.preferences.preserveSubtitles)
                        }
                        HStack(spacing: 24) {
                            Toggle("Automatically Reveal Completed Output", isOn: $appState.exportSettings.autoRevealInFinder)
                                .onChange(of: appState.exportSettings.autoRevealInFinder) { _, v in
                                    appState.preferences.exportSettings.autoRevealInFinder = v
                                }
                            Toggle("Completion Notifications", isOn: $appState.exportSettings.sendCompletionNotification)
                                .onChange(of: appState.exportSettings.sendCompletionNotification) { _, v in
                                    appState.preferences.exportSettings.sendCompletionNotification = v
                                }
                        }
                    }
                }

                // Advanced FFmpeg Configuration
                StudioCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderView(
                            "Advanced FFmpeg Configuration",
                            subtitle: "Inspect the dynamically constructed FFmpeg command or append validated expert flags.",
                            systemImage: "terminal"
                        )

                        HStack {
                            Text("Generated Command Preview (Read-Only)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(copiedCommand ? "Copied!" : "Copy Command") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(appState.liveCommandPreview, forType: .string)
                                copiedCommand = true
                                Task {
                                    try? await Task.sleep(for: .seconds(1.5))
                                    copiedCommand = false
                                }
                            }
                            .controlSize(.small)
                        }

                        ScrollView(.horizontal, showsIndicators: true) {
                            Text(appState.liveCommandPreview)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(10)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.black.opacity(0.35))
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                        Divider().opacity(0.4)

                        Toggle("Enable Expert Mode (Custom FFmpeg Arguments)", isOn: $appState.compressionSettings.expertModeEnabled)

                        if appState.compressionSettings.expertModeEnabled {
                            VStack(alignment: .leading, spacing: 6) {
                                TextField(
                                    "e.g. -tune film -g 60 -bf 2",
                                    text: $appState.compressionSettings.customFFmpegArguments
                                )
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.callout, design: .monospaced))
                                .onChange(of: appState.compressionSettings.customFFmpegArguments) { _, newVal in
                                    do {
                                        _ = try CustomArgumentsValidator.parseAndValidate(newVal)
                                        customArgsValidationError = nil
                                    } catch let err as JobError {
                                        customArgsValidationError = err.userMessage
                                    } catch {
                                        customArgsValidationError = error.localizedDescription
                                    }
                                }

                                if let validationErr = customArgsValidationError {
                                    Text(validationErr)
                                        .font(.caption)
                                        .foregroundStyle(StudioTheme.danger)
                                } else {
                                    Text("Executed directly via Process argument array — shell operators and reserved I/O flags are blocked.")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
    }
}
