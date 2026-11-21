#!/bin/bash
# 生成占位 AppIcon.icns（纯色 Android 绿 #3DDC84）。后续可替换为正式图标。
set -euo pipefail
cd "$(dirname "$0")/.."

ICONSET_DIR=$(mktemp -d)
ICONSET="$ICONSET_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"

# 用 Python 标准库生成纯色 1024×1024 PNG（不依赖 ImageMagick/PIL）。
python3 - "$ICONSET/base.png" <<'EOF'
import sys, zlib, struct
W = H = 1024
r, g, b = 0x3D, 0xDC, 0x84  # Android 绿
def chunk(t, d):
    return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
ihdr = struct.pack('>IIBBBBB', W, H, 8, 2, 0, 0, 0)  # 8-bit RGB
row = b'\x00' + bytes([r, g, b]) * W
png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(row * H)) + chunk(b'IEND', b'')
open(sys.argv[1], 'wb').write(png)
EOF

for s in 16 32 128 256 512; do
  sips -z "$s" "$s" "$ICONSET/base.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  s2=$((s * 2))
  sips -z "$s2" "$s2" "$ICONSET/base.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done

iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
rm -rf "$ICONSET_DIR"
echo "生成 Resources/AppIcon.icns"
