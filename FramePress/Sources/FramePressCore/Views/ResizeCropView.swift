import SwiftUI

public struct ResizeCropView: View {
    @Bindable public var appState: AppState
    @State private var customWidthText: String = "1920"
    @State private var customHeightText: String = "1080"
    @State private var customColor: Color = .black
    @State private var isDetectingSubject: Bool = false

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let video = appState.selectedVideo {
                    VideoPreviewPlayerView(
                        video: video,
                        settings: $appState.compressionSettings,
                        showCropControls: true,
                        showTrimControls: true
                    ) { currentTime in
                        Task {
                            isDetectingSubject = true
                            await appState.applySmartSubjectCrop(at: currentTime)
                            isDetectingSubject = false
                        }
                    }

                    if let status = appState.statusBannerMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(StudioTheme.accent)
                            Text(status)
                                .font(.caption)
                            Spacer()
                            Button("Dismiss") { appState.statusBannerMessage = nil }
                                .controlSize(.mini)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(StudioTheme.accent.opacity(0.12)))
                    }

                    // Aspect Ratio Selection
                    StudioCard {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderView(
                                "Aspect Ratio & Resolution",
                                subtitle: "Independently reframe videos for Reels/Shorts (9:16), Instagram (4:5, 1:1), YouTube (16:9), or Cinema (2.39:1).",
                                systemImage: "aspectratio"
                            )

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                                ForEach(AspectRatioPreset.allCases) { ratio in
                                    aspectButton(ratio, source: video.metadata)
                                }
                            }

                            let presets = appState.compressionSettings.aspectRatioPreset.resolutionPresets
                            if !presets.isEmpty {
                                Text("Resolution Presets (\(appState.compressionSettings.aspectRatioPreset.rawValue))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 4)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(presets) { res in
                                            let isChosen = !appState.compressionSettings.preserveOriginalResolution
                                                && appState.compressionSettings.targetWidth == res.width
                                                && appState.compressionSettings.targetHeight == res.height
                                            Button {
                                                appState.compressionSettings.preserveOriginalResolution = false
                                                appState.compressionSettings.targetWidth = res.width
                                                appState.compressionSettings.targetHeight = res.height
                                                syncCustomInputs()
                                            } label: {
                                                Text(res.label)
                                                    .font(.caption.weight(.medium))
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .fill(isChosen ? StudioTheme.accent.opacity(0.20) : Color.primary.opacity(0.06))
                                                    )
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .strokeBorder(isChosen ? StudioTheme.accent : Color.clear, lineWidth: 1)
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }

                            Divider().opacity(0.4)

                            // Custom Width & Height Inputs + Automatic Aspect Ratio Calculation
                            HStack(spacing: 16) {
                                Toggle(
                                    "Preserve Original Dimensions (\(video.metadata.formattedResolution))",
                                    isOn: $appState.compressionSettings.preserveOriginalResolution
                                )
                                .onChange(of: appState.compressionSettings.preserveOriginalResolution) { _, preserve in
                                    if preserve {
                                        appState.compressionSettings.aspectRatioPreset = .original
                                    }
                                }

                                Spacer()

                                HStack(spacing: 8) {
                                    Text("W:")
                                        .font(.caption.weight(.semibold))
                                    TextField("Width", text: $customWidthText)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 76)
                                        .onSubmit { applyCustomDimensions() }
                                        .onChange(of: customWidthText) { _, _ in applyCustomDimensions() }

                                    Text("× H:")
                                        .font(.caption.weight(.semibold))
                                    TextField("Height", text: $customHeightText)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 76)
                                        .onSubmit { applyCustomDimensions() }
                                        .onChange(of: customHeightText) { _, _ in applyCustomDimensions() }

                                    let dims = appState.compressionSettings.resolvedDimensions(for: video.metadata)
                                    Text("Ratio: \(calculatedAspectText(w: dims.width, h: dims.height))")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundStyle(StudioTheme.accent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(StudioTheme.accent.opacity(0.12)))
                                }
                            }
                        }
                    }

                    // Transformation Mode (Crop / Fit / Stretch)
                    StudioCard {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeaderView(
                                "Aspect Ratio Transformation Mode",
                                subtitle: "Choose how FramePress adapts your footage when source and target aspect ratios differ.",
                                systemImage: "rectangle.arrowtriangle.2.outward"
                            )

                            HStack(spacing: 12) {
                                ForEach(AspectTransformMode.allCases) { mode in
                                    transformModeCard(mode)
                                }
                            }

                            if appState.compressionSettings.transformMode == .cropToFill {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Text("Crop Position")
                                            .font(.subheadline.weight(.medium))
                                        Spacer()
                                        Button("Center") {
                                            appState.compressionSettings.cropOffsetX = 0
                                            appState.compressionSettings.cropOffsetY = 0
                                        }
                                        .controlSize(.small)

                                        Button {
                                            Task {
                                                isDetectingSubject = true
                                                await appState.applySmartSubjectCrop(at: 0.5)
                                                isDetectingSubject = false
                                            }
                                        } label: {
                                            Label(isDetectingSubject ? "Detecting…" : "Smart Subject Crop", systemImage: "sparkles")
                                        }
                                        .controlSize(.small)
                                        .disabled(isDetectingSubject)
                                    }

                                    HStack(spacing: 16) {
                                        HStack {
                                            Text("Horizontal:")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Slider(value: $appState.compressionSettings.cropOffsetX, in: -1.0...1.0)
                                                .tint(StudioTheme.accent)
                                        }
                                        HStack {
                                            Text("Vertical:")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Slider(value: $appState.compressionSettings.cropOffsetY, in: -1.0...1.0)
                                                .tint(StudioTheme.accent)
                                        }
                                    }
                                }
                            } else if appState.compressionSettings.transformMode == .fitWithPadding {
                                HStack(spacing: 16) {
                                    Picker("Background Padding", selection: $appState.compressionSettings.paddingStyle) {
                                        ForEach(PaddingStyle.allCases) { style in
                                            Text(style.rawValue).tag(style)
                                        }
                                    }
                                    .frame(maxWidth: 320)

                                    if appState.compressionSettings.paddingStyle == .customColor {
                                        ColorPicker("Padding Color", selection: $customColor, supportsOpacity: false)
                                            .onChange(of: customColor) { _, newColor in
                                                if let nsColor = NSColor(newColor).usingColorSpace(.deviceRGB) {
                                                    appState.compressionSettings.paddingColor = RGBColor(
                                                        red: Double(nsColor.redComponent),
                                                        green: Double(nsColor.greenComponent),
                                                        blue: Double(nsColor.blueComponent)
                                                    )
                                                }
                                            }
                                    }
                                    Spacer()
                                }
                            } else if appState.compressionSettings.transformMode == .stretch {
                                HStack(spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(StudioTheme.warning)
                                    Text("Warning: Stretch mode forces the image into the target dimensions without preserving proportions, which can distort faces and objects.")
                                        .font(.caption)
                                        .foregroundStyle(StudioTheme.warning)
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 8).fill(StudioTheme.warning.opacity(0.12)))
                            }
                        }
                    }

                    EstimationAndExportBar(appState: appState, video: video, primaryButtonTitle: "Export Resized Video")
                } else {
                    VideoImportHeroView(appState: appState)
                }
            }
            .padding(22)
        }
        .onAppear {
            syncCustomInputs()
            customColor = appState.compressionSettings.paddingColor.swiftUIColor
        }
    }

    @ViewBuilder
    private func aspectButton(_ ratio: AspectRatioPreset, source: VideoMetadata) -> some View {
        let selected = appState.compressionSettings.aspectRatioPreset == ratio
        Button {
            appState.compressionSettings.aspectRatioPreset = ratio
            if ratio == .original {
                appState.compressionSettings.preserveOriginalResolution = true
                appState.compressionSettings.targetWidth = source.displayWidth
                appState.compressionSettings.targetHeight = source.displayHeight
            } else if ratio == .custom {
                appState.compressionSettings.preserveOriginalResolution = false
            } else {
                appState.compressionSettings.preserveOriginalResolution = false
                if let firstPreset = ratio.resolutionPresets.first(where: { $0.width <= 1920 && $0.height <= 1920 }) ?? ratio.resolutionPresets.first {
                    appState.compressionSettings.targetWidth = firstPreset.width
                    appState.compressionSettings.targetHeight = firstPreset.height
                }
            }
            syncCustomInputs()
        } label: {
            Text(ratio.rawValue)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(selected ? StudioTheme.accent.opacity(0.18) : Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(selected ? StudioTheme.accent : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1)
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func transformModeCard(_ mode: AspectTransformMode) -> some View {
        let selected = appState.compressionSettings.transformMode == mode
        Button {
            appState.compressionSettings.transformMode = mode
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(mode.rawValue)
                    .font(.subheadline.weight(.semibold))
                Text(mode.description)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(selected ? StudioTheme.accent.opacity(0.14) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(selected ? StudioTheme.accent : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func syncCustomInputs() {
        if let video = appState.selectedVideo {
            let dims = appState.compressionSettings.resolvedDimensions(for: video.metadata)
            customWidthText = "\(dims.width)"
            customHeightText = "\(dims.height)"
        } else {
            customWidthText = "\(appState.compressionSettings.targetWidth)"
            customHeightText = "\(appState.compressionSettings.targetHeight)"
        }
    }

    private func applyCustomDimensions() {
        guard let w = Int(customWidthText), let h = Int(customHeightText), w >= 16, h >= 16 else { return }
        appState.compressionSettings.preserveOriginalResolution = false
        appState.compressionSettings.aspectRatioPreset = .custom
        appState.compressionSettings.targetWidth = w % 2 == 0 ? w : w + 1
        appState.compressionSettings.targetHeight = h % 2 == 0 ? h : h + 1
    }

    private func calculatedAspectText(w: Int, h: Int) -> String {
        guard w > 0, h > 0 else { return "—" }
        func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
        let d = max(gcd(w, h), 1)
        let rw = w / d
        let rh = h / d
        if rw <= 32 && rh <= 32 {
            return "\(rw):\(rh)"
        }
        return String(format: "%.2f:1", Double(w) / Double(h))
    }
}
