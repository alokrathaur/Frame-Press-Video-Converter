# FFmpeg & Third-Party Licensing and Attribution

FramePress runs all video inspection, compression, transcoding, resizing, and cropping locally on macOS using bundled **FFmpeg** and **FFprobe** binaries.

## FFmpeg & Bundled Shared Libraries

- **FFmpeg / FFprobe (v9.0.2)**
  - Website: https://ffmpeg.org
  - License: Because the bundled FFmpeg build enables `--enable-gpl` and `--enable-version3` (for `libx264`, `libx265`, and other GPL codecs), the bundled FFmpeg binary distribution is licensed under the **GNU General Public License v3 (GPLv3)** or later.
  - Note: FramePress executes `ffmpeg` and `ffprobe` strictly as separate child processes via standard I/O (`Process`), and does not statically or dynamically link `libav*` inside the Swift application binary.

### Included Third-Party Libraries (Dynamically Linked by Bundled FFmpeg)

- **x264** (`libx264`) — GPLv2+ (H.264 / AVC software encoder)
- **x265** (`libx265`) — GPLv2+ (H.265 / HEVC software encoder)
- **SVT-AV1** (`libsvtav1`) — BSD-3-Clause Clear / Alliance for Open Media Patent License 1.0 (AV1 encoder)
- **dav1d** (`libdav1d`) — BSD-2-Clause (AV1 decoder)
- **libvpx** (`libvpx-vp9`) — BSD-3-Clause (VP8 / VP9 codec)
- **libopus** — BSD-3-Clause (Opus audio codec)
- **LAME** (`libmp3lame`) — LGPLv2+ (MP3 audio encoder)
- **libvmaf** — BSD-2-Clause-Patent (Perceptual video quality assessment)
- **OpenSSL 3** (`libssl`, `libcrypto`) — Apache-2.0
- **Apple VideoToolbox & AudioToolbox** — macOS system frameworks (hardware acceleration on Apple Silicon)

## Corresponding Source & Compliance

Users and distributors of GPL-licensed FFmpeg binaries can obtain the exact build configuration via `ffmpeg -version` inside `FramePress.app/Contents/Resources/FFmpeg/bin/ffmpeg` and source archives from the upstream FFmpeg (https://ffmpeg.org/download.html), x264, and x265 repositories.
