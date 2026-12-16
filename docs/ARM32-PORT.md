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

This is a build-time integration and source-level launch-path change. The Box86 executable has not yet been run on the Infinix device, so actual execution and performance remain unverified.

## Still required for Windows programs

**The current APK is not yet an end-to-end Windows EXE runner.** Box86 emulates Linux x86 programs; it does not include Wine or the guest's x86 Linux libraries. Remaining work includes:

1. Add a 32-bit x86 Wine runtime compatible with Box86 and package its required x86 libraries.
2. Ensure the ARM32 RootFS contains the ARM libraries Box86 needs to wrap, with correct library paths and Android shared-memory integration.
3. Make the launcher choose a Wine x86 binary and configure Wine/Wineprefix for the Box86 path.
4. Validate graphics, audio, input, filesystem, and process lifecycle on the actual phone.
5. Test real 32-bit Windows programs and record compatibility/performance results.

The current build verifies the Android APK ABI, the embedded Box86 archive, and the Box86 executable's ELF architecture. It does not claim that Wine or Windows EXE execution has passed.

## Build

The repository's `app` directory is a pinned Git submodule. Clone with submodules:

```bash
git clone --recurse-submodules https://github.com/khalilxmodz-stack/Winlator32.git
cd Winlator32
tools/prepare-app-arm32.sh
tools/build-box86-arm32.sh
cd app
./gradlew assembleDebug
```

The APK is written to:

```text
app/app/build/outputs/apk/debug/app-debug.apk
```

GitHub Actions runs the same Box86 and APK build on pushes to `main`, verifies the ARM32 native libraries and bundled Box86 assets, and publishes the debug APK as a workflow artifact.

## Upstream and licenses

This project is a fork of [Winlator](https://github.com/brunodev85/winlator). Box86 source and license notices are from [ptitSeb/box86](https://github.com/ptitSeb/box86). Third-party components remain subject to their respective licenses; see the repository `LICENSE` and upstream component notices.
