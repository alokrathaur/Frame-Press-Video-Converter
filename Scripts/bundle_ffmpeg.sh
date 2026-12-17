#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FFMPEG_SRC="${FFMPEG_SRC:-$(command -v ffmpeg || true)}"
FFPROBE_SRC="${FFPROBE_SRC:-$(command -v ffprobe || true)}"

if [[ -z "$FFMPEG_SRC" || -z "$FFPROBE_SRC" ]]; then
  echo "Error: ffmpeg and ffprobe must be installed (e.g. brew install ffmpeg)." >&2
  exit 1
fi

DEST_ROOT="$ROOT_DIR/FramePress/Resources/FFmpeg"
BIN_DIR="$DEST_ROOT/bin"
LIB_DIR="$DEST_ROOT/lib"

rm -rf "$DEST_ROOT"
mkdir -p "$BIN_DIR" "$LIB_DIR"

cp -L "$FFMPEG_SRC" "$BIN_DIR/ffmpeg"
cp -L "$FFPROBE_SRC" "$BIN_DIR/ffprobe"
chmod +x "$BIN_DIR/ffmpeg" "$BIN_DIR/ffprobe"

python3 - "$BIN_DIR/ffmpeg" "$BIN_DIR/ffprobe" "$LIB_DIR" <<'PY'
import os
import shutil
import subprocess
import sys

ffmpeg_bin, ffprobe_bin, lib_dir = sys.argv[1], sys.argv[2], sys.argv[3]

def otool_deps(path):
    out = subprocess.check_output(["otool", "-L", path], text=True)
    deps = []
    for line in out.splitlines()[1:]:
        dep = line.strip().split(" (")[0]
        deps.append(dep)
    return deps

def is_non_system(dep):
    if dep.startswith("/System/") or dep.startswith("/usr/lib/"):
        return False
    return dep.startswith("/") or dep.startswith("@")

# Collect all non-system transitive dylibs
copied = {}  # realpath -> dest_filename
queue = [ffmpeg_bin, ffprobe_bin]
processed_binaries = set()

while queue:
    current = queue.pop(0)
    if current in processed_binaries:
        continue
    processed_binaries.add(current)

    for dep in otool_deps(current):
        if not is_non_system(dep):
            continue
        if dep.startswith("@"):
            continue
        real_dep = os.path.realpath(dep)
        if not os.path.exists(real_dep):
            continue
        if real_dep not in copied:
            base = os.path.basename(dep)
            # Avoid collision
            dest = os.path.join(lib_dir, base)
            if os.path.exists(dest):
                base = os.path.basename(real_dep)
                dest = os.path.join(lib_dir, base)
            shutil.copy2(real_dep, dest)
            os.chmod(dest, 0o755)
            copied[real_dep] = os.path.basename(dest)
            queue.append(dest)

# Map any original dependency path -> @loader_path/... or @executable_path/...
def rewrite_binary(path, is_exe):
    deps = otool_deps(path)
    prefix = "@executable_path/../lib" if is_exe else "@loader_path"
    if not is_exe:
        lib_name = os.path.basename(path)
        subprocess.run(["install_name_tool", "-id", f"@loader_path/{lib_name}", path], check=True)
    for dep in deps:
        if not is_non_system(dep):
            continue
        if dep.startswith("@"):
            continue
        real_dep = os.path.realpath(dep)
        if real_dep in copied:
            target_name = copied[real_dep]
            new_ref = f"{prefix}/{target_name}"
            subprocess.run(["install_name_tool", "-change", dep, new_ref, path], check=True)

rewrite_binary(ffmpeg_bin, True)
rewrite_binary(ffprobe_bin, True)
for dest_name in sorted(set(copied.values())):
    rewrite_binary(os.path.join(lib_dir, dest_name), False)

print(f"Bundled {len(set(copied.values()))} dylibs into {lib_dir}")
PY

# Ad-hoc codesign all bundled libs and executables for Apple Silicon
for lib in "$LIB_DIR"/*.dylib; do
  codesign --force --sign - "$lib" >/dev/null 2>&1
done
codesign --force --sign - "$BIN_DIR/ffmpeg" >/dev/null 2>&1
codesign --force --sign - "$BIN_DIR/ffprobe" >/dev/null 2>&1

echo "Verification of bundled ffmpeg:"
"$BIN_DIR/ffmpeg" -version | head -n 2
echo "Verification of bundled ffprobe:"
"$BIN_DIR/ffprobe" -version | head -n 2
echo "Checking for any remaining /opt/homebrew references:"
if otool -L "$BIN_DIR/ffmpeg" "$BIN_DIR/ffprobe" "$LIB_DIR"/*.dylib | grep -q "/opt/homebrew"; then
  echo "Warning: /opt/homebrew reference still found!" >&2
  otool -L "$BIN_DIR/ffmpeg" "$BIN_DIR/ffprobe" "$LIB_DIR"/*.dylib | grep "/opt/homebrew"
  exit 1
else
  echo "Clean! Zero /opt/homebrew references remain."
fi
