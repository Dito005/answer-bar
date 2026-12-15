#!/bin/zsh
set -euo pipefail

cd "$(dirname "$0")"

APP="build/Answer Bar.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)"
if [[ ! -d "$SDK/System/Library/Frameworks/Speech.framework" ]]; then
  SDK="$(xcode-select -p)/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
fi

swiftc -O -parse-as-library -module-name AnswerBar \
  -target arm64-apple-macos26.0 \
  -sdk "$SDK" \
  -framework AppKit \
  -framework FoundationModels \
  -framework Carbon \
  -framework ApplicationServices \
  -framework Security \
  -framework ScreenCaptureKit \
  -framework PDFKit \
  -framework Speech \
  -framework AVFoundation \
  -framework CoreServices \
  -o "$APP/Contents/MacOS/AnswerBar" \
  Sources/*.swift

cp Info.plist "$APP/Contents/Info.plist"

python3 - <<'PY'
import struct, zlib
from pathlib import Path

def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

def png(size):
    radius = int(size * 0.22)
    raw = bytearray()
    for y in range(size):
        raw.append(0)
        for x in range(size):
            raw.extend(pixel(x, y, size, radius))
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")

def inside_round(x, y, size, radius):
    if radius <= x < size - radius and radius <= y < size - radius:
        return True
    if x < radius and y < radius:
        return (x - radius) ** 2 + (y - radius) ** 2 <= radius ** 2
    if x >= size - radius and y < radius:
        return (x - (size - radius - 1)) ** 2 + (y - radius) ** 2 <= radius ** 2
    if x < radius and y >= size - radius:
        return (x - radius) ** 2 + (y - (size - radius - 1)) ** 2 <= radius ** 2
    if x >= size - radius and y >= size - radius:
        return (x - (size - radius - 1)) ** 2 + (y - (size - radius - 1)) ** 2 <= radius ** 2
    return 0 <= x < size and 0 <= y < size

def dist_to_segment(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    length = dx * dx + dy * dy
    if length == 0:
        return ((px - ax) ** 2 + (py - ay) ** 2) ** 0.5
    t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / length))
    qx, qy = ax + t * dx, ay + t * dy
    return ((px - qx) ** 2 + (py - qy) ** 2) ** 0.5

def pixel(x, y, size, radius):
    if not inside_round(x, y, size, radius):
        return (0, 0, 0, 0)
    # White "A" on a near-black tile.
    cx = size / 2
    top = size * 0.22
    foot = size * 0.78
    half = size * 0.26
    thickness = max(size * 0.075, 1)
    left = dist_to_segment(x, y, cx, top, cx - half, foot)
    right = dist_to_segment(x, y, cx, top, cx + half, foot)
    bar_y = size * 0.58
    on_bar = abs(y - bar_y) <= thickness * 0.72 and (cx - half * 0.46) <= x <= (cx + half * 0.46)
    if left <= thickness or right <= thickness or on_bar:
        return (255, 255, 255, 255)
    return (22, 22, 24, 255)

root = Path("build/Answer Bar.app/Contents/Resources")
iconset = Path("build/AppIcon.iconset")
iconset.parent.mkdir(exist_ok=True)
if iconset.exists():
    for child in iconset.iterdir():
        child.unlink()
else:
    iconset.mkdir()
names = {
    16: ["icon_16x16.png"],
    32: ["icon_16x16@2x.png", "icon_32x32.png"],
    64: ["icon_32x32@2x.png"],
    128: ["icon_128x128.png"],
    256: ["icon_128x128@2x.png", "icon_256x256.png"],
    512: ["icon_256x256@2x.png", "icon_512x512.png"],
    1024: ["icon_512x512@2x.png"],
}
for size, filenames in names.items():
    data = png(size)
    for name in filenames:
        (iconset / name).write_bytes(data)
import subprocess
subprocess.check_call(["iconutil", "-c", "icns", str(iconset), "-o", str(root / "AppIcon.icns")])
PY

codesign --force --sign "${SIGN_ID:--}" --identifier com.adeel.answerbar "$APP"
codesign --verify --strict "$APP"
echo "Built $APP"
