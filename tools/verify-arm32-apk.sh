#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APK="${1:-$ROOT_DIR/app/app/build/outputs/apk/debug/app-debug.apk}"
if [[ ! -f "$APK" ]]; then
  echo "ERROR: APK not found: $APK" >&2
  exit 1
fi

python3 - "$APK" "$ROOT_DIR" <<'PY'
from pathlib import Path
from zipfile import ZipFile
import io
import struct
import subprocess
import sys
import tarfile
import tempfile

apk = Path(sys.argv[1])
source_root = Path(sys.argv[2]).resolve()
components_source = (source_root / "app/app/src/main/java/com/winlator/core/GeneralComponents.java")
launcher_source = (source_root / "app/app/src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java")
rootfs_installer_source = (source_root / "app/app/src/main/java/com/winlator/xenvironment/RootFSInstaller.java")
wine_info_source = (source_root / "app/app/src/main/java/com/winlator/core/WineInfo.java")
container_manager_source = (source_root / "app/app/src/main/java/com/winlator/container/ContainerManager.java")
container_source = (source_root / "app/app/src/main/java/com/winlator/container/Container.java")
default_version_source = (source_root / "app/app/src/main/java/com/winlator/core/DefaultVersion.java")
display_source = (source_root / "app/app/src/main/java/com/winlator/XServerDisplayActivity.java")
if not all(path.is_file() for path in (components_source, launcher_source, rootfs_installer_source, wine_info_source, container_manager_source, container_source, default_version_source, display_source)):
    raise SystemExit("ERROR: ARM32/Wine32 application overlay sources are missing; run tools/prepare-app-arm32.sh first")
components_text = components_source.read_text(encoding="utf-8")
launcher_text = launcher_source.read_text(encoding="utf-8")
rootfs_installer_text = rootfs_installer_source.read_text(encoding="utf-8")
wine_info_text = wine_info_source.read_text(encoding="utf-8")
container_manager_text = container_manager_source.read_text(encoding="utf-8")
container_text = container_source.read_text(encoding="utf-8")
default_version_text = default_version_source.read_text(encoding="utf-8")
display_text = display_source.read_text(encoding="utf-8")
asset_folder = components_text.split("private String assetFolder()", 1)[1].split("private File getSource", 1)[0]
install_mode = components_text.split("private InstallMode getInstallMode()", 1)[1].split("private boolean isVersioned()", 1)[0]
versioned = components_text.split("private boolean isVersioned()", 1)[1].split("}", 1)[0]
if 'case BOX86:' not in asset_folder or 'return "box86";' not in asset_folder:
    raise SystemExit("ERROR: Box86 built-in asset folder is not mapped to assets/box86")
if 'this == Type.BOX86' not in install_mode or 'this == BOX86' not in versioned:
    raise SystemExit("ERROR: Box86 is not fully registered as a built-in/versioned component")
if 'BOX86_LD_LIBRARY_PATH' not in launcher_text or '/usr/local/bin/box86 ' not in launcher_text:
    raise SystemExit("ERROR: guest launcher is not configured to execute through Box86")
if 'WINEARCH' not in launcher_text or 'WINELOADER' not in launcher_text or '/usr/lib/wine/wine' not in launcher_text:
    raise SystemExit("ERROR: guest launcher is not configured for the bundled 32-bit Wine loader")
if 'BOX86_PATH' not in launcher_text or 'BOX86_DYNAREC_BIGBLOCK", "0"' not in launcher_text:
    raise SystemExit("ERROR: Box86 child-program lookup or low-memory dynarec tuning is missing")
if 'MESA_SHADER_CACHE_MAX_SIZE=128MB' not in container_text:
    raise SystemExit("ERROR: ARM32 default Mesa shader cache has not been reduced")
if '"512MB".equals(envVars.get("MESA_SHADER_CACHE_MAX_SIZE"))' not in display_text:
    raise SystemExit("ERROR: existing ARM32 containers are not migrated from the old Mesa cache default")
if 'ddrawWrapper = DXWrappers.CNC_DDRAW' not in display_text or 'commandLine.contains("ra95.exe")' not in display_text:
    raise SystemExit("ERROR: Red Alert does not select the CnC-DDraw compatibility wrapper")
if 'renderer=opengl' not in display_text:
    raise SystemExit("ERROR: Red Alert CnC-DDraw profile does not prefer the OpenGL renderer")
if 'wine32/rootfs-i386.tzst' not in rootfs_installer_text or 'LATEST_VERSION = 26' not in rootfs_installer_text:
    raise SystemExit("ERROR: RootFS installer does not extract the Wine32 overlay/version")
if 'MAIN_WINE_VERSION = "5.0.3"' not in wine_info_text:
    raise SystemExit("ERROR: main Wine version is not set to the bundled i386 runtime")
if 'clean Win32 prefix skeleton' not in container_manager_text:
    raise SystemExit("ERROR: container creation still uses the upstream WoW64 prefix template")
if 'wineprefixNeedsUpdate", "t"' not in container_manager_text or 'dosdevices' not in container_manager_text:
    raise SystemExit("ERROR: new Win32 prefixes are not prepared for first-boot wineboot")
if 'DEFAULT_DXWRAPPER = DXWrappers.WINED3D' not in container_text:
    raise SystemExit("ERROR: ARM32 containers do not default to the non-Vulkan WineD3D wrapper")
if 'DEFAULT_WINCOMPONENTS = "direct3d=0' not in container_text:
    raise SystemExit("ERROR: ARM32 containers still enable optional native Direct3D DLLs by default")
if 'WINED3D = WineInfo.MAIN_WINE_VERSION' not in default_version_text:
    raise SystemExit("ERROR: default WineD3D is not the version bundled with Wine32")
if 'wincomponents = Container.FALLBACK_WINCOMPONENTS;' not in display_text:
    raise SystemExit("ERROR: migrated ARM32 containers still use optional WoW64/native Windows components")
if 'if (!android.os.Process.is64Bit()) {' not in display_text:
    raise SystemExit("ERROR: existing containers are not protected from Vulkan-only DXVK on ARM32")
if 'if (android.os.Process.is64Bit()) GeneralComponents.extractFile(GeneralComponents.Type.VKD3D' not in display_text:
    raise SystemExit("ERROR: ARM32 still attempts to install Vulkan-only VKD3D")
required = {
    "lib/armeabi-v7a/libwinlator.so",
    "lib/armeabi-v7a/libvirglrenderer.so",
    "lib/armeabi-v7a/libgladiorenderer.so",
    "lib/armeabi-v7a/libmidihandler.so",
    "assets/graphics_driver/gladio-1.2.tzst",
    "assets/graphics_driver/virgl-23.1.9.tzst",
    "assets/dxwrapper/cnc-ddraw-6.6/ddraw.tzst",
}
box86_archive_name = "assets/box86/box86-0.3.9.tzst"
box86_rc_name = "assets/box86/default.box86rc"

def verify_arm_elf(data: bytes, label: str, *, executable: bool = False) -> None:
    if len(data) < 20 or data[:4] != bytes((0x7f, 0x45, 0x4c, 0x46)):
        raise SystemExit(f"ERROR: {label} is not a valid ELF file")
    elf_class, elf_data = data[4], data[5]
    endian = "<" if elf_data == 1 else ">"
    machine = struct.unpack_from(endian + "H", data, 18)[0]
    if elf_class != 1 or machine != 40:
        raise SystemExit(f"ERROR: {label} is not ELF32/ARM (class={elf_class}, machine={machine})")
    if executable and data[16:18] not in (b"\x02\x00", b"\x03\x00"):
        raise SystemExit(f"ERROR: {label} is not an ELF executable")
    print(f"OK: {label} is ELF32/ARM")

with ZipFile(apk) as archive:
    names = set(archive.namelist())
    missing = sorted(required - names)
    if missing:
        raise SystemExit("ERROR: missing ARM32 native libraries:\\n  " + "\\n  ".join(missing))
    if box86_archive_name not in names or box86_rc_name not in names:
        raise SystemExit("ERROR: Box86 component archive/config is missing from APK")
    arm64 = sorted(name for name in names if name.startswith("lib/arm64-v8a/"))
    if arm64:
        raise SystemExit("ERROR: ARM64 libraries unexpectedly packaged:\\n  " + "\\n  ".join(arm64))

    for name in sorted(required):
        verify_arm_elf(archive.read(name), name)

    box86_compressed = archive.read(box86_archive_name)
    graphics_archives = {
        name: archive.read(name)
        for name in (
            "assets/graphics_driver/gladio-1.2.tzst",
            "assets/graphics_driver/virgl-23.1.9.tzst",
            "assets/dxwrapper/cnc-ddraw-6.6/ddraw.tzst",
        )
    }
    if not archive.read(box86_rc_name).startswith(b"#"):
        raise SystemExit("ERROR: Box86 default configuration is empty or malformed")

with tempfile.TemporaryDirectory(prefix="winlator32-box86-verify-") as temp_dir:
    temp = Path(temp_dir)
    compressed = temp / "box86.tzst"
    raw_tar = temp / "box86.tar"
    compressed.write_bytes(box86_compressed)
    subprocess.run(["zstd", "-d", "-q", "-f", str(compressed), "-o", str(raw_tar)], check=True)

    with tarfile.open(raw_tar, "r:") as package:
        members = {member.name.lstrip("./"): member for member in package.getmembers()}
        binary_member = members.get("usr/local/bin/box86")
        rc_member = members.get("etc/box86.box86rc")
        manifest_member = members.get("box86-manifest.json")
        if binary_member is None or rc_member is None or manifest_member is None:
            raise SystemExit("ERROR: Box86 archive is missing executable, config, or install manifest")
        binary_file = package.extractfile(binary_member)
        if binary_file is None:
            raise SystemExit("ERROR: could not read Box86 executable from archive")
        verify_arm_elf(binary_file.read(), "Box86 runtime", executable=True)

    for index, (asset_name, compressed_data) in enumerate(graphics_archives.items()):
        compressed_asset = temp / f"graphics-{index}.tzst"
        raw_asset = temp / f"graphics-{index}.tar"
        compressed_asset.write_bytes(compressed_data)
        subprocess.run(["zstd", "-q", "-t", str(compressed_asset)], check=True)
        subprocess.run(["zstd", "-q", "-d", "-f", str(compressed_asset), "-o", str(raw_asset)], check=True)
        with tarfile.open(raw_asset, "r:") as asset_tar:
            members = [member for member in asset_tar.getmembers() if member.isfile()]
            if not members:
                raise SystemExit(f"ERROR: {asset_name} contains no files")
            if asset_name.endswith("/ddraw.tzst"):
                ddraw_dlls = [member for member in members if member.name.lower().endswith("ddraw.dll")]
                if not ddraw_dlls:
                    raise SystemExit("ERROR: CnC-DDraw archive has no ddraw.dll")
                dll_file = asset_tar.extractfile(ddraw_dlls[0])
                if dll_file is None or not dll_file.read(2) == b"MZ":
                    raise SystemExit("ERROR: CnC-DDraw ddraw.dll is not a valid Windows PE file")
        print(f"OK: packaged graphics/game asset verified: {asset_name}")

print(f"PASS: {apk} contains ARM32 Winlator, Box86, Gladio, VirGL, and CnC-DDraw assets.")
PY
