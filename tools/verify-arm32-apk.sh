#!/usr/bin/env bash
set -euo pipefail

APK="${1:-app/app/build/outputs/apk/debug/app-debug.apk}"
if [[ ! -f "$APK" ]]; then
  echo "ERROR: APK not found: $APK" >&2
  exit 1
fi

python3 - "$APK" <<'PY'
from pathlib import Path
from zipfile import ZipFile
import struct
import sys

apk = Path(sys.argv[1])
required = {
    "lib/armeabi-v7a/libwinlator.so",
    "lib/armeabi-v7a/libvirglrenderer.so",
    "lib/armeabi-v7a/libgladiorenderer.so",
    "lib/armeabi-v7a/libmidihandler.so",
}
required_assets = {
    "assets/box86/box86-0.3.9.tzst",
    "assets/box86/default.box86rc",
}

with ZipFile(apk) as archive:
    names = set(archive.namelist())
    missing = sorted(required - names)
    missing_assets = sorted(required_assets - names)
    arm64 = sorted(name for name in names if name.startswith("lib/arm64-v8a/"))
    if missing:
        raise SystemExit("ERROR: missing ARM32 native libraries:\\n  " + "\\n  ".join(missing))
    if missing_assets:
        raise SystemExit("ERROR: missing Box86 runtime assets:\\n  " + "\\n  ".join(missing_assets))
    print("OK: Box86 ARM32 runtime package is embedded in the APK")
    if arm64:
        raise SystemExit("ERROR: ARM64 libraries unexpectedly packaged:\\n  " + "\\n  ".join(arm64))

    for name in sorted(required):
        data = archive.read(name)
        if len(data) < 20 or data[:4] != bytes((0x7f, 0x45, 0x4c, 0x46)):
            raise SystemExit(f"ERROR: {name} is not a valid ELF shared library")
        elf_class, elf_data = data[4], data[5]
        endian = "<" if elf_data == 1 else ">"
        machine = struct.unpack_from(endian + "H", data, 18)[0]
        if elf_class != 1 or machine != 40:
            raise SystemExit(f"ERROR: {name} is not ELF32/ARM (class={elf_class}, machine={machine})")
        print(f"OK: {name} is ELF32/ARM")

print(f"PASS: {apk} contains the expected armeabi-v7a native libraries only.")
PY
