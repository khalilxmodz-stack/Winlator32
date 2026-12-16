#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
if [[ -z "$ANDROID_NDK_HOME" || ! -f "$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" ]]; then
  echo "ERROR: Android NDK toolchain not found. Set ANDROID_NDK_HOME." >&2
  exit 1
fi

# Pinned upstream source revision. The version is checked against box86version.h.
BOX86_COMMIT="bb716a2a6576cc06da811bf55e31e2f6f03b7596"
BOX86_VERSION="0.3.9"
WORK_DIR="${RUNNER_TEMP:-$ROOT_DIR/.build}/box86-arm32"
SOURCE_DIR="$WORK_DIR/source"
BUILD_DIR="$WORK_DIR/build"
STAGING_DIR="$WORK_DIR/staging"
ASSET_DIR="$ROOT_DIR/app/app/src/main/assets/box86"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
git init "$SOURCE_DIR"
git -C "$SOURCE_DIR" remote add origin https://github.com/ptitSeb/box86.git
git -C "$SOURCE_DIR" fetch --depth=1 origin "$BOX86_COMMIT"
git -C "$SOURCE_DIR" checkout --detach FETCH_HEAD

python3 - "$SOURCE_DIR/src/box86version.h" "$BOX86_VERSION" <<'PY'
from pathlib import Path
import sys

header_path = Path(sys.argv[1])
header = header_path.read_text(encoding="utf-8")
expected = sys.argv[2]
definitions = {}
for line in header.splitlines():
    fields = line.strip().split()
    if len(fields) >= 3 and fields[0] == "#define" and fields[1].startswith("BOX86_"):
        definitions[fields[1]] = fields[2]

parts = {}
for name in ("MAJOR", "MINOR", "REVISION"):
    value = definitions.get("BOX86_" + name)
    if value is None or not value.isdigit():
        raise SystemExit(f"Missing or invalid BOX86_{name} in {header_path}")
    parts[name] = value

actual = ".".join((parts["MAJOR"], parts["MINOR"], parts["REVISION"]))
if actual != expected:
    raise SystemExit(f"Pinned Box86 source version mismatch: expected {expected}, got {actual}")
print(f"Building Box86 {actual} from pinned source revision")
PY

cmake -S "$SOURCE_DIR" -B "$BUILD_DIR" \
  -DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK_HOME/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=armeabi-v7a \
  -DANDROID_PLATFORM=android-31 \
  -DANDROID_ARM_NEON=TRUE \
  -DANDROID=ON \
  -DARM_DYNAREC=ON \
  -DNO_CONF_INSTALL=ON \
  -DNO_LIB_INSTALL=ON \
  -DNOGIT=ON \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_FLAGS="-marm" \
  -DCMAKE_ASM_FLAGS="-marm"

cmake --build "$BUILD_DIR" --target box86 --parallel 2

BOX86_BIN="$BUILD_DIR/box86"
if [[ ! -x "$BOX86_BIN" ]]; then
  echo "ERROR: Box86 build output not found: $BOX86_BIN" >&2
  exit 1
fi

python3 - "$BOX86_BIN" <<'PY'
from pathlib import Path
import struct
import sys

path = Path(sys.argv[1])
data = path.read_bytes()[:64]
if len(data) < 20 or data[:4] != bytes((0x7f, 0x45, 0x4c, 0x46)):
    raise SystemExit("Box86 output is not an ELF executable")
if data[4] != 1 or data[5] not in (1, 2):
    raise SystemExit(f"Box86 output is not ELF32: class={data[4]}, data={data[5]}")
machine = struct.unpack_from("<H" if data[5] == 1 else ">H", data, 18)[0]
if machine != 40:
    raise SystemExit(f"Box86 output is not ARM: e_machine={machine}, expected 40")
print("Verified Box86 output: ELF32 / ARM")
PY

rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR/usr/local/bin" \
         "$STAGING_DIR/usr/lib/box86-i386-linux-gnu" \
         "$STAGING_DIR/etc" \
         "$ASSET_DIR"

install -m 0755 "$BOX86_BIN" "$STAGING_DIR/usr/local/bin/box86"
install -m 0644 "$SOURCE_DIR/system/box86.box86rc" "$STAGING_DIR/etc/box86.box86rc"

# Include Box86's small x86 helper libraries used by its wrapper layer.
for library in libgcc_s.so.1 libpng12.so.0 libstdc++.so.5 libstdc++.so.6 libunwind.so.8; do
  if [[ -f "$SOURCE_DIR/x86lib/$library" ]]; then
    install -m 0644 "$SOURCE_DIR/x86lib/$library" "$STAGING_DIR/usr/lib/box86-i386-linux-gnu/$library"
  fi
done

python3 - "$STAGING_DIR" "$BOX86_VERSION" <<'PY'
from pathlib import Path
import json
import sys

staging = Path(sys.argv[1])
version = sys.argv[2]
files = []
for path in sorted(staging.rglob("*")):
    if path.is_file():
        relative = path.relative_to(staging).as_posix()
        files.append({"source": relative, "target": "/" + relative})

manifest = {
    "type": "BOX86",
    "versionName": version,
    "files": files,
}
(staging / "box86-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
print(f"Created Box86 install manifest with {len(files)} files")
PY

# Write the tar stream to disk first, then compress it separately.
# This avoids failures in tar's built-in zstd pipe on some hosted runners.
RAW_ARCHIVE="$WORK_DIR/box86-$BOX86_VERSION.tar"
COMPRESSED_ARCHIVE="$ASSET_DIR/box86-$BOX86_VERSION.tzst"

tar -cf "$RAW_ARCHIVE" -C "$STAGING_DIR" .
test -s "$RAW_ARCHIVE"
zstd -q -T0 -19 -f "$RAW_ARCHIVE" -o "$COMPRESSED_ARCHIVE"
test -s "$COMPRESSED_ARCHIVE"
zstd -q -t "$COMPRESSED_ARCHIVE"
install -m 0644 "$SOURCE_DIR/system/box86.box86rc" "$ASSET_DIR/default.box86rc"

ARCHIVE_LIST="$WORK_DIR/box86-archive-files.txt"
tar --zstd -tf "$COMPRESSED_ARCHIVE" > "$ARCHIVE_LIST"
grep -q 'usr/local/bin/box86' "$ARCHIVE_LIST"
grep -q 'etc/box86.box86rc' "$ARCHIVE_LIST"
grep -q 'box86-manifest.json' "$ARCHIVE_LIST"

echo "Packaged Box86 $BOX86_VERSION into app assets:"
ls -lh "$ASSET_DIR/box86-$BOX86_VERSION.tzst" "$ASSET_DIR/default.box86rc"
