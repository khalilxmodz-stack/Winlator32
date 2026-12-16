# CI build notes

The ARM32 workflow installs only the current Android SDK packages it needs.

- `android-actions/setup-android` is configured with `packages: platform-tools`; the obsolete SDK package named `tools` is intentionally not requested.
- The build job installs Android platform 35, build-tools 35.0.0, NDK 24.0.8215888, and CMake 3.22.1.
- The preparation script applies the ARM32 overlay to the pinned app submodule at build time, leaving the upstream submodule pointer unchanged.
- The artifact is accepted only after the APK's JNI libraries are checked for ELF32 / ARM (EABI32).

A successful build at this stage verifies only the ARM32 Android APK shell and its native libraries. It does not yet certify Box86, Wine, or execution of Windows programs.
