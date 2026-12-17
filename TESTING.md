# Testing & Verification Guide

## Automated Test Suite

Run the Swift Testing suite (which uses the bundled self-contained `ffmpeg` and `ffprobe` binaries inside `FramePress/Resources/FFmpeg/bin/`):

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
swift test --sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
  -Xswiftc -plugin-path \
  -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

*(In Xcode, open `FramePress.xcodeproj` and press `⌘U`.)*

## Covered Test Scenarios

### Unit & Logic Verification
1. **Compression Preset CRFs:** Verifies H.264 (18/20/23/26/30) and H.265 (20/23/26/29/32) preset mappings.
2. **FFprobe Metadata Parsing:** Verifies JSON decoding of rotation side-data (`-90°` → upright display dimensions `1080×1920`), variable frame rate detection, multiple audio tracks, subtitle tracks, and metadata tags.
3. **Custom Argument Security Validator:** Verifies tokenization of quoted flags and rejection of shell metacharacters (`;`, `|`, `&`, `$`, `<`, `>`) and reserved I/O flags (`-i`, `-y`, `-progress`, `pipe:`).
4. **Compression Estimator:** Verifies CRF-based output size estimates, savings percentage, and target-file-size bitrate calculation.
5. **Dynamic FFmpeg Command Builder:** Verifies argument-array construction (`libx265` with `hvc1`, `crop`/`scale=flags=lanczos`, `-progress pipe:1`) with filenames containing spaces and parentheses.
6. **Non-Overwriting Output Resolution:** Verifies automatic increment naming (`clip_compressed.mp4`, `clip_compressed (2).mp4`) and strict overwrite refusal mode.

### Real FFmpeg / FFprobe End-to-End Integration Tests
Using freshly generated media fixtures via FFmpeg `lavfi` (`testsrc2` + `sine`):
- **MOV → MP4 (H.265 / HEVC):** Preserves 1920×1080 resolution, reports live progress callbacks, reduces file size, leaves source intact, and passes FFprobe output verification.
- **MKV Multi-Audio + SRT Subtitles → MP4:** Preserves both audio streams (`2ch` × 2) and text subtitle stream (`mov_text`).
- **AVI (`mpeg4` + `mp3`) → MP4 (H.264 + AAC):** Clean container & codec conversion.
- **Aspect Ratio Crop to Fill (`16:9` → `9:16` `1080×1920`):** Verifies upright `1080×1920` dimensions with `crop` + `scale` + `setsar=1`.
- **Aspect Ratio Fit with Blurred Padding (`9:16` → `16:9` `1280×720`):** Verifies `split` + `gblur` + `overlay` filtergraph produces exact `1280×720`.
- **4K Silent Video (`3840×2160`, no audio) → Square `1:1` (`1080×1080`) with Black Padding:** Handles `-an` without errors.
- **Apple Silicon VideoToolbox (`hevc_videotoolbox`):** Verifies hardware-accelerated HEVC encoding on arm64.
- **Target File Size (2-pass `libx264`) + Segment Trim:** Verifies trimmed duration and two-pass target bitrate execution.
- **WEBM (`libvpx-vp9` + `libopus`):** Verifies WebM muxing and VP9/Opus encoding.
- **Variable Frame Rate (VFR) Input:** Verifies clean inspection and transcoding.
- **Corrupt Media Handling:** Verifies invalid header bytes produce a friendly `JobError` without crashing.
- **Thumbnail, Frame Extraction & Vision Smart Subject Crop:** Verifies thumbnail generation for MKV and Vision subject detection.
- **Batch Queue Execution:** Verifies `ProcessingViewModel` sequential execution (`maxConcurrentJobs = 1`) and history recording.
