#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${RUNNER_TEMP:-$ROOT_DIR/.build}/wine32-rootfs"
STAGING_DIR="$WORK_DIR/root"
ASSET_DIR="$ROOT_DIR/app/app/src/main/assets/wine32"
RAW_ARCHIVE="$WORK_DIR/wine32-rootfs.tar"
COMPRESSED_ARCHIVE="$ASSET_DIR/rootfs-i386.tzst"

rm -rf "$WORK_DIR"
mkdir -p "$STAGING_DIR" "$ASSET_DIR"
command -v docker >/dev/null 2>&1 || { echo "ERROR: Docker is required." >&2; exit 1; }
command -v zstd >/dev/null 2>&1 || { echo "ERROR: zstd is required." >&2; exit 1; }

docker run --rm --platform linux/386 \
  -v "$STAGING_DIR:/stage/root" \
  i386/debian:bullseye-slim \
  /bin/sh -euxc '
    printf "%s\n" \
      "deb [check-valid-until=no] http://archive.debian.org/debian bullseye main contrib non-free" \
      > /etc/apt/sources.list
    apt-get -o Acquire::Check-Valid-Until=false update
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      wine wine32 libwine fonts-wine

    # Exercise Wine and the 32-bit wineserver in the same i386 userspace before packaging.
    export WINEARCH=win32
    export WINEPREFIX=/tmp/winlator32-wine-smoke
    export WINEDEBUG=-all
    export WINEDLLOVERRIDES=mscoree,mshtml=d
    rm -rf "$WINEPREFIX"
    mkdir -p "$WINEPREFIX"
    wine --version
    wineserver -v
    wineserver -p
    wineboot -u
    test -s "$WINEPREFIX/system.reg"
    test -s "$WINEPREFIX/user.reg"
    wineserver -k
    echo "PASS: i386 Wine, wineserver, and Win32 prefix initialization"
    mkdir -p /stage/root/lib /stage/root/usr/lib /stage/root/usr/local/bin /stage/root/usr/share
    cp -a /lib/ld-linux.so.2 /stage/root/lib/
    cp -a /lib/i386-linux-gnu /stage/root/lib/
    cp -a /usr/lib/i386-linux-gnu /stage/root/usr/lib/
    cp -a /usr/lib/wine /stage/root/usr/lib/
    if [ -d /usr/share/wine ]; then cp -a /usr/share/wine /stage/root/usr/share/; fi
    if [ -d /usr/share/fonts/truetype/wine ]; then
      mkdir -p /stage/root/usr/share/fonts/truetype
      cp -a /usr/share/fonts/truetype/wine /stage/root/usr/share/fonts/truetype/
    fi
    ln -sf /usr/lib/wine/wine /stage/root/usr/local/bin/wine
    ln -sf /usr/lib/wine/wineserver32 /stage/root/usr/local/bin/wineserver
    ln -sf /usr/lib/wine/wineserver32 /stage/root/usr/lib/wine/wineserver
    dpkg-query -W -f="\${Package}=\${Version}\n" wine wine32 libwine fonts-wine \
      > /stage/root/wine32-packages.txt
    printf "Wine32 build root: Debian Bullseye i386\n" >> /stage/root/wine32-packages.txt
    apt-get clean
    rm -rf /var/lib/apt/lists/*
  '

test -x "$STAGING_DIR/usr/lib/wine/wine"
test -x "$STAGING_DIR/usr/lib/wine/wineserver32"
# The loader is often an absolute symlink; check its link and staged target separately.
test -L "$STAGING_DIR/lib/ld-linux.so.2"
find "$STAGING_DIR/lib/i386-linux-gnu" -maxdepth 1 -type f -name 'ld-*.so' -size +0c | grep -q . || {
  echo "ERROR: i386 glibc dynamic loader target was not staged." >&2
  find "$STAGING_DIR/lib" -maxdepth 3 -type f -o -type l >&2
  exit 1
}
# Debian Bullseye's Wine 5.0.3 package uses a flat i386 Wine module directory.
test -d "$STAGING_DIR/usr/lib/i386-linux-gnu/wine" || { echo "ERROR: Wine i386 modules directory missing" >&2; exit 1; }
test -s "$STAGING_DIR/usr/lib/i386-linux-gnu/wine/ntdll.dll.so" || { echo "ERROR: Wine i386 ntdll.dll.so missing" >&2; exit 1; }
test -s "$STAGING_DIR/usr/lib/i386-linux-gnu/wine/fakedlls/ntdll.dll" || { echo "ERROR: Wine i386 fake ntdll.dll missing" >&2; exit 1; }
tar --numeric-owner --owner=0 --group=0 -cf "$RAW_ARCHIVE" -C "$STAGING_DIR" .
test -s "$RAW_ARCHIVE"
zstd -q -T0 -19 -f "$RAW_ARCHIVE" -o "$COMPRESSED_ARCHIVE"
zstd -q -t "$COMPRESSED_ARCHIVE"
echo "Created Wine 32-bit runtime overlay:"
du -h "$COMPRESSED_ARCHIVE"
cat "$STAGING_DIR/wine32-packages.txt"
