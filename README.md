# FramePress — Native macOS Video Compressor & Converter

**FramePress** is a native Swift 6 / SwiftUI macOS application built for Apple Silicon (M1, M2, M3, M4 and newer) that compresses, converts, crops, and resizes videos completely locally using a self-contained bundled **FFmpeg** & **FFprobe** engine.

## Features

- **100% Local Processing:** Zero cloud uploads, zero external APIs, zero analytics.
- **Self-Contained FFmpeg & FFprobe:** Bundled directly inside `FramePress.app/Contents/Resources/FFmpeg/` with relinked dylibs (`@executable_path` / `@loader_path`) — users never need to install FFmpeg separately.
- **Wide Format Support:** MP4, MOV, MKV, AVI, WEBM, M4V, FLV, WMV, MPEG, MPG, TS, MTS, M2TS, 3GP, and GIF.
- **Intelligent Compression:**
  - Preserves original resolution, aspect ratio, and frame rate by default.
  - Presets: *Maximum Quality*, *High Quality*, *Balanced*, *Smaller File*, *Extreme Compression*, and *Custom* CRF.
  - Encoders: H.265 / HEVC (`libx265` / `hevc_videotoolbox`), H.264 (`libx264` / `h264_videotoolbox`), AV1 (`libsvtav1`), ProRes (`prores_ks` / `prores_videotoolbox`), VP9 (`libvpx-vp9`), and lossless *Stream Copy*.
  - Target File Size (MB) mode with bitrate calculation and 2-pass encoding for H.264 / HEVC software mode.
- **Resolution & Aspect Ratio Transformer:**
  - Presets: Original, 16:9, 9:16, 1:1, 4:5, 5:4, 4:3, 3:4, 21:9, 2.39:1, and Custom dimensions.
  - Modes: *Crop to Fill* (interactive drag + Apple Vision *Smart Subject Crop*), *Fit with Padding* (Black, Blurred Video, Custom Color), and *Stretch* (with distortion warning).
  - Real-time preview player (AVKit for native containers + FFmpeg frame scrubbing for MKV/AVI/WEBM/etc.), Side-by-Side comparison, and segment trimming.
- **Batch Processing & History:**
  - Multi-file & recursive folder import, configurable concurrency (defaults to 1 simultaneous job for 8 GB M1 Macs), pause/resume (`SIGSTOP`/`SIGCONT`), cancel, retry, and persistent export history.

## Requirements

- macOS 14.0 Sonoma or later
- Apple Silicon (M1 / M2 / M3 / M4+)

## Building from Source

### Using Swift Package Manager / CLI Scripts

```bash
# 1. Bundle standalone FFmpeg + FFprobe + dylibs (if re-bundling from Homebrew)
./Scripts/bundle_ffmpeg.sh

# 2. Run automated unit & FFmpeg integration tests
swift test

# 3. Build release .app bundle and DMG installer
./Scripts/build_app.sh
./Scripts/build_dmg.sh
```

### Using Xcode

Open `FramePress.xcodeproj` in Xcode 16+ on macOS, select the `FramePress` macOS scheme, and press `⌘R` to build and run.

## Project Architecture

```
FramePress/
├── Sources/
│   ├── FramePressApp/          # @main SwiftUI application entry & AppDelegate
│   └── FramePressCore/
│       ├── App/                # AppState
│       ├── Models/             # VideoFile, VideoMetadata, CompressionSettings, ExportSettings, ProcessingJob
│       ├── Services/           # FFprobeService, FFmpegService, FFmpegCommandBuilder, CompressionEstimator,
│       │                       # VideoMetadataService, VideoPreviewService, FileManagerService, PersistenceService
│       ├── ViewModels/         # ProcessingViewModel (batch queue & concurrency)
│       └── Views/              # DashboardView, VideoImportView, CompressionView, ConversionView,
│                               # ResizeCropView, BatchQueueView, ProcessingView, HistoryView, SettingsView
├── Resources/
│   ├── FFmpeg/                 # Relinked standalone ffmpeg, ffprobe & 19 dylibs
│   ├── Assets.xcassets/        # AppIcon.appiconset
│   ├── AppIcon.icns
│   ├── Info.plist
│   └── FramePress.entitlements
├── Scripts/                    # bundle_ffmpeg.sh, generate_icon.swift, generate_xcodeproj.py, build_app.sh, build_dmg.sh
├── Tests/FramePressTests/      # Swift Testing unit & end-to-end FFmpeg suite
├── FramePress.xcodeproj/       # Xcode project
└── Package.swift               # Swift 6 Package manifest
```
