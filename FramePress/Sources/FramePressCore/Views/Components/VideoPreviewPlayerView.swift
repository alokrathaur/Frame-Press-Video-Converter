import AVFoundation
import AVKit
import SwiftUI

public enum PreviewDisplayMode: String, CaseIterable, Identifiable {
    case output = "Output Preview"
    case original = "Original"
    case sideBySide = "Side by Side"

    public var id: String { rawValue }
}

public struct VideoPreviewPlayerView: View {
    public let video: VideoFile
    @Binding public var settings: CompressionSettings
    public var showCropControls: Bool = false
    public var showTrimControls: Bool = true
    public var onSmartCropRequested: ((TimeInterval) -> Void)?

    @State private var displayMode: PreviewDisplayMode = .output
    @State private var player: AVPlayer?
    @State private var isPlaying: Bool = false
    @State private var currentTime: TimeInterval = 0
    @State private var fallbackFrame: NSImage?
    @State private var blurredBackgroundFrame: NSImage?
    @State private var isLoadingFrame: Bool = false
    @State private var timeObserverToken: Any?
    @State private var lastScrubFrameFetch: Date = .distantPast
    @State private var dragStartOffset: CGSize?

    public init(
        video: VideoFile,
        settings: Binding<CompressionSettings>,
        showCropControls: Bool = false,
        showTrimControls: Bool = true,
        onSmartCropRequested: ((TimeInterval) -> Void)? = nil
    ) {
        self.video = video
        self._settings = settings
        self.showCropControls = showCropControls
        self.showTrimControls = showTrimControls
        self.onSmartCropRequested = onSmartCropRequested
    }

    private var targetDimensions: (width: Int, height: Int) {
        settings.resolvedDimensions(for: video.metadata)
    }

    private var targetAspect: Double {
        let dims = targetDimensions
        return Double(dims.width) / Double(max(dims.height, 1))
    }

    private var sourceAspect: Double {
        video.metadata.computedAspectRatio
    }

    public var body: some View {
        StudioCard(padding: 14) {
            VStack(spacing: 12) {
                // Header bar
                HStack {
                    Picker("Preview Mode", selection: $displayMode) {
                        ForEach(PreviewDisplayMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)

                    Spacer()

                    let dims = targetDimensions
                    Text("Target: \(dims.width) × \(dims.height)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                }

                // Viewport area
                Group {
                    if displayMode == .sideBySide {
                        HStack(spacing: 12) {
                            VStack(spacing: 4) {
                                Text("ORIGINAL (\(video.metadata.formattedResolution))")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                originalViewport
                            }
                            VStack(spacing: 4) {
                                Text("OUTPUT (\(targetDimensions.width) × \(targetDimensions.height))")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(StudioTheme.accent)
                                outputTransformedViewport
                            }
                        }
                    } else if displayMode == .original {
                        originalViewport
                    } else {
                        outputTransformedViewport
                    }
                }
                .frame(height: 270)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                // Playback & Scrubber Controls
                HStack(spacing: 12) {
                    Button {
                        togglePlayPause()
                    } label: {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(StudioTheme.accent.opacity(0.20)))
                            .foregroundStyle(StudioTheme.accent)
                    }
                    .buttonStyle(.plain)
                    .help(video.isNativelyPlayableInAVPlayer ? "Play / Pause" : "Step / Scrub Frame Preview")

                    Text(TimeFormatting.formatTimecode(currentTime))
                        .font(.system(.caption, design: .monospaced))
                        .frame(width: 58, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { currentTime },
                            set: { newVal in
                                seek(to: newVal)
                            }
                        ),
                        in: 0...max(video.metadata.duration, 0.1)
                    )
                    .tint(StudioTheme.accent)

                    Text(TimeFormatting.formatTimecode(video.metadata.duration))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .trailing)
                }

                if !video.isNativelyPlayableInAVPlayer {
                    HStack(spacing: 6) {
                        Image(systemName: "film.stack")
                            .foregroundStyle(StudioTheme.accent)
                        Text("FFmpeg Frame Preview active for \(video.metadata.containerDisplayName) container — scrubbing updates live frames.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }

                if showTrimControls {
                    trimControlsBar
                }
            }
        }
        .onAppear { setupPlayer() }
        .onChange(of: video.id) { _, _ in setupPlayer() }
        .onChange(of: settings.paddingStyle) { _, newStyle in
            if newStyle == .blurred {
                refreshBlurredBackground()
            }
        }
        .onDisappear { teardownPlayer() }
    }

    @ViewBuilder
    private var originalViewport: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                sourceMediaContent
                    .aspectRatio(sourceAspect, contentMode: .fit)
                    .frame(maxWidth: geo.size.width, maxHeight: geo.size.height)
            }
        }
    }

    @ViewBuilder
    private var outputTransformedViewport: some View {
        GeometryReader { geo in
            let boxSize = fittedSize(aspect: targetAspect, inside: geo.size)
            ZStack {
                Color.black.opacity(0.35)

                // Output Target Frame
                ZStack {
                    paddingBackgroundLayer(frameSize: boxSize)

                    Group {
                        switch settings.transformMode {
                        case .cropToFill:
                            cropToFillLayer(frameSize: boxSize)
                        case .fitWithPadding:
                            sourceMediaContent
                                .aspectRatio(sourceAspect, contentMode: .fit)
                                .frame(width: boxSize.width, height: boxSize.height)
                        case .stretch:
                            sourceMediaContent
                                .frame(width: boxSize.width, height: boxSize.height)
                        }
                    }
                }
                .frame(width: boxSize.width, height: boxSize.height)
                .clipped()
                .overlay(
                    Rectangle()
                        .strokeBorder(StudioTheme.accent.opacity(0.75), lineWidth: 1.5)
                )
                .overlay(alignment: .topLeading) {
                    if showCropControls && settings.transformMode == .cropToFill {
                        Text("Drag frame to adjust crop")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(6)
                    }
                }
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            guard settings.transformMode == .cropToFill else { return }
                            if dragStartOffset == nil {
                                dragStartOffset = CGSize(width: settings.cropOffsetX, height: settings.cropOffsetY)
                            }
                            let start = dragStartOffset ?? .zero
                            let dx = -value.translation.width / max(boxSize.width * 0.45, 1)
                            let dy = -value.translation.height / max(boxSize.height * 0.45, 1)
                            settings.cropOffsetX = min(max(start.width + dx, -1.0), 1.0)
                            settings.cropOffsetY = min(max(start.height + dy, -1.0), 1.0)
                        }
                        .onEnded { _ in
                            dragStartOffset = nil
                        }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func paddingBackgroundLayer(frameSize: CGSize) -> some View {
        switch settings.paddingStyle {
        case .black:
            Color.black
        case .customColor:
            settings.paddingColor.swiftUIColor
        case .blurred:
            if let blurred = blurredBackgroundFrame {
                Image(nsImage: blurred)
                    .resizable()
                    .scaledToFill()
                    .frame(width: frameSize.width, height: frameSize.height)
                    .clipped()
            } else {
                Color.black
                    .onAppear { refreshBlurredBackground() }
            }
        }
    }

    @ViewBuilder
    private func cropToFillLayer(frameSize: CGSize) -> some View {
        let fillScale = max(frameSize.width / max(sourceAspect, 0.01), frameSize.height)
        let contentW = fillScale * sourceAspect
        let contentH = fillScale
        let overflowX = max(contentW - frameSize.width, 0)
        let overflowY = max(contentH - frameSize.height, 0)
        let shiftX = -settings.cropOffsetX * (overflowX / 2.0)
        let shiftY = -settings.cropOffsetY * (overflowY / 2.0)

        sourceMediaContent
            .frame(width: contentW, height: contentH)
            .offset(x: shiftX, y: shiftY)
    }

    @ViewBuilder
    private var sourceMediaContent: some View {
        if video.isNativelyPlayableInAVPlayer, let player {
            AVPlayerSurfaceView(player: player)
        } else if let frame = fallbackFrame {
            Image(nsImage: frame)
                .resizable()
                .scaledToFill()
        } else if let thumbURL = video.thumbnailURL, let thumb = NSImage(contentsOf: thumbURL) {
            Image(nsImage: thumb)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Color.black
                if isLoadingFrame {
                    ProgressView()
                } else {
                    Image(systemName: "film")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var trimControlsBar: some View {
        VStack(spacing: 6) {
            HStack {
                Toggle("Trim Segment", isOn: $settings.trimEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                if settings.trimEnabled {
                    Spacer()
                    Text("Start: \(TimeFormatting.formatTimecode(settings.trimStartSeconds))")
                        .font(.system(.caption, design: .monospaced))
                    Button("Set In") {
                        let end = settings.trimEndSeconds ?? video.metadata.duration
                        settings.trimStartSeconds = min(currentTime, max(end - 0.5, 0))
                    }
                    .controlSize(.small)

                    Text("End: \(TimeFormatting.formatTimecode(settings.trimEndSeconds ?? video.metadata.duration))")
                        .font(.system(.caption, design: .monospaced))
                    Button("Set Out") {
                        settings.trimEndSeconds = max(currentTime, settings.trimStartSeconds + 0.5)
                    }
                    .controlSize(.small)

                    Button("Reset") {
                        settings.trimStartSeconds = 0
                        settings.trimEndSeconds = video.metadata.duration
                    }
                    .controlSize(.small)
                } else {
                    Spacer()
                    if showCropControls, let onSmartCropRequested {
                        Button {
                            onSmartCropRequested(currentTime)
                        } label: {
                            Label("Smart Subject Crop", systemImage: "sparkles")
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private func setupPlayer() {
        teardownPlayer()
        currentTime = 0
        isPlaying = false

        if video.isNativelyPlayableInAVPlayer {
            let avPlayer = AVPlayer(url: video.url)
            avPlayer.actionAtItemEnd = .pause
            let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
            let token = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
                MainActor.assumeIsolated {
                    self.currentTime = time.seconds
                    if time.seconds >= max(video.metadata.duration - 0.05, 0) {
                        self.isPlaying = false
                    }
                }
            }
            self.player = avPlayer
            self.timeObserverToken = token
        }

        Task {
            isLoadingFrame = true
            let frame = await VideoPreviewService.extractFrame(for: video, at: min(1.0, video.metadata.duration * 0.1))
            self.fallbackFrame = frame
            if settings.paddingStyle == .blurred {
                refreshBlurredBackground()
            }
            isLoadingFrame = false
        }
    }

    private func teardownPlayer() {
        if let token = timeObserverToken, let player {
            player.removeTimeObserver(token)
        }
        player?.pause()
        player = nil
        timeObserverToken = nil
    }

    private func togglePlayPause() {
        if let player {
            if isPlaying {
                player.pause()
                isPlaying = false
            } else {
                if currentTime >= max(video.metadata.duration - 0.1, 0) {
                    seek(to: 0)
                }
                player.play()
                isPlaying = true
            }
        } else {
            // Step forward 1 second in frame-preview mode
            let next = currentTime + 1.0 >= video.metadata.duration ? 0 : currentTime + 1.0
            seek(to: next)
        }
    }

    private func seek(to seconds: TimeInterval) {
        currentTime = min(max(seconds, 0), video.metadata.duration)
        if let player {
            let cm = CMTime(seconds: currentTime, preferredTimescale: 600)
            player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        let now = Date()
        if !video.isNativelyPlayableInAVPlayer || settings.paddingStyle == .blurred {
            if now.timeIntervalSince(lastScrubFrameFetch) > 0.18 {
                lastScrubFrameFetch = now
                let targetTime = currentTime
                Task {
                    if let frame = await VideoPreviewService.extractFrame(for: video, at: targetTime, maxWidth: 720) {
                        self.fallbackFrame = frame
                        if settings.paddingStyle == .blurred {
                            self.blurredBackgroundFrame = VideoPreviewService.makeBlurredBackground(from: frame)
                        }
                    }
                }
            }
        }
    }

    private func refreshBlurredBackground() {
        if let frame = fallbackFrame {
            blurredBackgroundFrame = VideoPreviewService.makeBlurredBackground(from: frame)
        }
    }

    private func fittedSize(aspect: Double, inside bounds: CGSize) -> CGSize {
        guard bounds.width > 0, bounds.height > 0, aspect > 0 else { return CGSize(width: 100, height: 100) }
        let containerAspect = bounds.width / bounds.height
        if aspect >= containerAspect {
            let w = bounds.width
            return CGSize(width: w, height: w / aspect)
        } else {
            let h = bounds.height
            return CGSize(width: h * aspect, height: h)
        }
    }
}

private struct AVPlayerSurfaceView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspectFill
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}
