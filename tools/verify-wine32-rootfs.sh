#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCHIVE="${1:-$ROOT_DIR/app/app/src/main/assets/wine32/rootfs-i386.tzst}"
if [[ ! -s "$ARCHIVE" ]]; then echo "ERROR: Wine32 RootFS overlay is missing: $ARCHIVE" >&2; exit 1; fi

python3 - "$ARCHIVE" <<'PY'
from pathlib import Path
import struct
import subprocess
import sys
import tarfile
import tempfile

archive = Path(sys.argv[1])
def verify_elf(data: bytes, path: str, expected_machine: int) -> None:
    if len(data) < 20 or data[:4] != b"\x7fELF":
        raise SystemExit(f"ERROR: {path} is not ELF")
    elf_class, elf_data = data[4], data[5]
    if elf_class != 1:
        raise SystemExit(f"ERROR: {path} is not ELF32 (class={elf_class})")
    endian = "<" if elf_data == 1 else ">"
    machine = struct.unpack_from(endian + "H", data, 18)[0]
    if machine != expected_machine:
        raise SystemExit(f"ERROR: {path} has ELF machine {machine}, expected {expected_machine}")
    print(f"OK: {path} is ELF32 machine={machine}")

with tempfile.TemporaryDirectory(prefix="winlator32-wine32-") as tmp:
    raw = Path(tmp) / "wine32.tar"
    subprocess.run(["zstd", "-q", "-d", "-f", str(archive), "-o", str(raw)], check=True)
    with tarfile.open(raw, "r:") as tar:
        members = {m.name.lstrip("./"): m for m in tar.getmembers()}
        required = ["usr/lib/wine/wine", "usr/lib/wine/wineserver32", "lib/ld-linux.so.2"]
        missing = [name for name in required if name not in members]
        if missing:
            raise SystemExit("ERROR: Wine32 archive is missing: " + ", ".join(missing))
        loader_link = members["lib/ld-linux.so.2"]
        if not loader_link.issym():
            raise SystemExit("ERROR: lib/ld-linux.so.2 must be the packaged i386 loader symlink")
        loader_candidates = [
            name for name in members
            if name.startswith("lib/i386-linux-gnu/ld-") and name.endswith(".so")
        ]
        if not loader_candidates:
            raise SystemExit("ERROR: the i386 glibc dynamic loader target is missing")
        for name in ("usr/lib/wine/wine", "usr/lib/wine/wineserver32", loader_candidates[0]):
            item = tar.extractfile(members[name])
            if item is None: raise SystemExit(f"ERROR: cannot read {name}")
            verify_elf(item.read(64), name, 3)
        ntdll_name = "usr/lib/i386-linux-gnu/wine/ntdll.dll.so"
        fake_ntdll_name = "usr/lib/i386-linux-gnu/wine/fakedlls/ntdll.dll"
        if ntdll_name not in members:
            raise SystemExit("ERROR: Wine32 i386 ntdll.dll.so is missing")
        if fake_ntdll_name not in members:
            raise SystemExit("ERROR: Wine32 i386 fake ntdll.dll is missing")
        item = tar.extractfile(members[ntdll_name])
        if item is None: raise SystemExit("ERROR: cannot read Wine32 ntdll.dll.so")
        verify_elf(item.read(64), ntdll_name, 3)
        if "wine32-packages.txt" not in members:
            raise SystemExit("ERROR: Wine32 package manifest is missing")
print(f"PASS: Wine32 x86 runtime and i386 RootFS libraries verified: {archive}")
PY
