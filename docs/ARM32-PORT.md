# Winlator32 ARM32 port status

## Target

Winlator32 is an experimental port of Winlator for devices whose Android userspace is 32-bit ARM:

- Android application ABI: `armeabi-v7a`
- Minimum Android API: 31, matching the Box86 executable's Android NDK target.
- Android runtime: `zygote32`
- The target test device reports `armv8l` from `uname -m`; Android exposes only 32-bit app ABIs.
- Initial target: Infinix Smart 9.

A 64-bit-capable CPU does not make a 32-bit Android userspace load 64-bit application libraries. The Android APK and its executable runtime must therefore be built for 32-bit ARM.

## Implemented: Box86 Android ARM32 integration

The project now builds and bundles Box86 as an Android ARM32 executable:

- Source: `ptitSeb/box86`, pinned to commit `bb716a2a6576cc06da811bf55e31e2f6f03b7596` (Box86 0.3.9).
- Target: Android NDK `armeabi-v7a`, API 31.
- Build options: Android platform support and ARM dynarec enabled.
- The build script checks that the output is ELF32 with ARM machine type before packaging.
- The APK includes `assets/box86/box86-0.3.9.tzst` and the default Box86 configuration.
- Winlator extracts the component into its RootFS and starts `/usr/local/bin/box86` instead of Box64.
- The launcher sets Box86 dynarec, logging, configuration, and x86 library search paths.
- The Settings page's runtime version selector now selects the bundled Box86 component.

This is a build-time integration and source-level launch-path change. The Box86 executable still requires an on-device runtime test, so actual execution and performance remain unverified.

## Wine32 and i386 RootFS overlay

The build now creates a separate Wine32 overlay from Debian Bullseye i386 packages:

- Wine / wine32 / libwine version: 5.0.3-3.
- The i386 package declares a minimum `libc6 >= 2.28`, compatible with the Ubuntu Focal RootFS baseline used by Winlator.
- The overlay includes `/lib/ld-linux.so.2` plus its i386 glibc target, `/lib/i386-linux-gnu`, `/usr/lib/i386-linux-gnu/wine` (including `ntdll.dll.so` and `fakedlls`), `/usr/lib/wine/wine`, and `wineserver32`.
- The APK installation path extracts this overlay after the upstream RootFS, and increments the RootFS/prefix migration version.
- The launcher starts the ELF32 Wine loader through Box86, supplies the i386 library search path through `BOX86_LD_LIBRARY_PATH`, and creates `WINEARCH=win32` prefixes.
- New main-Wine containers no longer reuse the upstream 64-bit WoW64 container template.
- Existing Winlator32 containers using the old `wine-10.10-custom` main identifier are still recognized during migration.

The 5.0.3 package is deliberately chosen for its i386/glibc baseline; it is not the newest Wine release. This overlay is a packaged integration, not proof that Wine has successfully started on the Android handset. It must still be exercised through Box86 on-device.

## Remaining validation

**Windows EXE and game compatibility are not yet confirmed.** Required handset tests:

1. Confirm Box86 itself starts and can execute a small i386 Linux binary.
2. Run the Wine32 loader with `--version`, then initialize a fresh Win32 prefix.
3. Run a simple Windows GUI executable and verify X11 drawing, not just mouse movement.
4. Test Red Alert and inspect Box86/Wine logs if the screen remains black.
5. Validate audio, input, filesystem access and process shutdown.

The APK verifier checks the Android ARM32 native libraries and embedded Box86 archive. A separate verifier checks that the Wine loader, wineserver, i386 glibc loader, and Wine's `ntdll.dll.so` module are ELF32/i386. Neither verifier can emulate the target Infinix phone; device runtime and performance remain unverified.

## Build

The repository's `app` directory is a pinned Git submodule. Clone with submodules:

```bash
git clone --recurse-submodules https://github.com/khalilxmodz-stack/Winlator32.git
cd Winlator32
tools/prepare-app-arm32.sh
tools/build-box86-arm32.sh
tools/build-wine32-rootfs.sh
tools/verify-wine32-rootfs.sh
cd app
./gradlew assembleDebug
```

The APK is written to:

```text
app/app/build/outputs/apk/debug/app-debug.apk
```

GitHub Actions builds Box86 and the Wine32 RootFS overlay, verifies both ELF architectures, builds the APK, checks the Wine32 archive embedded in the APK, and publishes the debug APK as a workflow artifact.

## Upstream and licenses

This project is a fork of [Winlator](https://github.com/brunodev85/winlator). Box86 source and license notices are from [ptitSeb/box86](https://github.com/ptitSeb/box86). Third-party components remain subject to their respective licenses; see the repository `LICENSE` and upstream component notices.
