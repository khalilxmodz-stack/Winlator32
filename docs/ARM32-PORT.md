# Winlator32 ARM32 port status

## Target

Winlator32 is an experimental port of Winlator for devices whose Android userspace is 32-bit ARM:

- Android application ABI: `armeabi-v7a`
- Android runtime: `zygote32`
- The target test device reports `armv8l` from `uname -m`; Android exposes only 32-bit app ABIs.
- Initial device target: Infinix Smart 9.

A 64-bit-capable CPU does not make a 32-bit Android userspace load 64-bit application libraries. The build must produce 32-bit ARM native libraries.

## Current first milestone

The ARM32 preparation script and CI workflow establish an ARMv7 APK build path:

- Restrict the Android app build to `armeabi-v7a`.
- Compile the generic Winlator, VirGL, and Gladio native targets for ARM32.
- Omit the upstream Vortek renderer and Adreno-specific `libadrenotools` target from ARM32 builds. The current upstream CMake project explicitly rejects non-`arm64-v8a` for that target.
- Provide a temporary JNI MIDI shim. The upstream prebuilt FluidSynth/Oboe and related libraries are bundled only under `arm64-v8a` in the pinned app submodule; MIDI therefore remains unavailable in the first ARM32 build.
- Select no Vulkan wrapper on ARM32 and keep Gladio as the default OpenGL path. This is a compatibility baseline, not a claim that graphics performance has already been validated on the Mali GPU.

The workflow verifies that the packaged native libraries are ELF32/ARM and uploads a debug APK artifact.

## Not implemented yet

**This milestone is not yet a working Windows application runner.** The upstream root filesystem and component packages are still centered on the existing Box64/x86-64 configuration. Before Windows programs can run on this target, the port still needs:

1. A tested Box86 build for the Android ARM32 environment.
2. A compatible 32-bit ARM glibc/root filesystem and its Android integration.
3. A 32-bit x86 Wine runtime and matching system libraries.
4. ARM32 component packaging, installation, launch configuration, and removal of Box64-only settings from the ARM32 UI.
5. Validation of OpenGL/VirGL, audio, input, filesystem access, and real Windows x86 applications on the device.

Do not install an ARM32 debug APK expecting it to run Windows EXE files until those runtime milestones are complete.

## Build

The repository's `app` directory is a pinned Git submodule. Clone with submodules:

```bash
git clone --recurse-submodules https://github.com/khalilxmodz-stack/Winlator32.git
cd Winlator32
tools/prepare-app-arm32.sh
cd app
./gradlew assembleDebug
```

The APK is written to:

```text
app/app/build/outputs/apk/debug/app-debug.apk
```

GitHub Actions runs the same preparation and build on pushes to `main`, verifies the ELF architecture of the native libraries, and publishes the debug APK as a workflow artifact.

## Upstream and licenses

This project is a fork of [Winlator](https://github.com/brunodev85/winlator). It retains upstream attribution and licensing. Third-party components remain subject to their respective licenses; see the repository `LICENSE` and upstream component notices.
