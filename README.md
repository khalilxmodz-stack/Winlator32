# Winlator32

**Experimental ARM32 port of [Winlator](https://github.com/brunodev85/winlator) for 32-bit Android devices.**

The target is Android API 31+ and its `armeabi-v7a` userspace, including ARMv8-capable CPUs that ship a 32-bit Android runtime. The first target device is the Infinix Smart 9.

> **Development status:** Box86 0.3.9 is built for Android ARMv7. CI now builds a separate Debian Bullseye i386 Wine 5.0.3 runtime overlay (including its i386 Linux libraries and loader), packages it in the APK, and configures clean Win32 prefixes. This is a runtime-integration milestone; Windows game execution and graphics compatibility still require testing on the target handset.

## Port status

| Component | ARM32 status |
|---|---|
| Android APK ABI | `armeabi-v7a` |
| Winlator JNI library | Built as ARM32 |
| Box86 | Built from pinned upstream source with Android NDK, ARM dynarec enabled, and packaged into the APK |
| Box86 launcher integration | Uses `/usr/local/bin/box86`, ARM32 environment variables, and Box86 config |
| VirGL / Gladio | Initial generic graphics paths included; device validation pending |
| Vortek / Adreno tools | Excluded from ARM32 build; current upstream implementation is ARM64-only |
| MIDI / FluidSynth | Temporarily disabled with a JNI shim until ARM32 dependencies are built |
| Box64 | Not used by the 32-bit Android launcher |
| 32-bit x86 Wine | Debian Bullseye Wine 5.0.3 i386 overlay built and packaged by CI |
| i386 Linux runtime | Includes the i386 loader and Wine dependency libraries in the RootFS overlay |
| Win32 Wine prefixes | Launcher sets WINEARCH=win32 and avoids reusing the upstream WoW64 prefix template |
| Windows EXE execution | Not yet validated on the target phone |
| Red Alert graphics | Black-screen report remains under investigation; input cursor alone does not prove rendering works |

Box86 is an ARM32 Android executable that emulates 32-bit x86 Linux userspace programs. It is not itself Wine and does not provide the x86 Linux runtime libraries required by Wine. See [docs/ARM32-PORT.md](docs/ARM32-PORT.md).

## Build

Clone the repository with its pinned submodules:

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

The Box86 build script downloads a pinned upstream Box86 revision, cross-compiles it for `armeabi-v7a` with the Android NDK, checks the resulting ELF32/ARM binary, and creates the bundled component archive under `app/app/src/main/assets/box86/`.

The Wine32 build script installs the pinned Debian Bullseye i386 Wine packages inside an isolated 32-bit container. It stages the i386 loader, Wine binaries, Wine modules and required i386 libraries into `app/app/src/main/assets/wine32/rootfs-i386.tzst`. The ARM32 app overlays this runtime onto the upstream Ubuntu Focal RootFS during installation. The verifier checks that the Wine loader, wineserver, glibc i386 loader and Wine's `ntdll.dll.so` module are ELF32/i386.

The debug APK is generated at `app/app/build/outputs/apk/debug/app-debug.apk`.

GitHub Actions performs the same preparation, Box86 build, APK build, ABI checks, and artifact upload on pushes to `main`.

## Upstream and credits

Winlator32 is based on [brunodev85/winlator](https://github.com/brunodev85/winlator) and uses [ptitSeb/box86](https://github.com/ptitSeb/box86). Thanks to the upstream maintainers and the developers of:

- [Wine](https://www.winehq.org/)
- [Mesa](https://www.mesa3d.org/)
- [DXVK](https://github.com/doitsujin/dxvk)
- [VKD3D](https://gitlab.winehq.org/wine/vkd3d)
- [GLIBC patches](https://github.com/termux-pacman/glibc-packages)

The upstream license and third-party license notices are retained in this repository. Each component remains subject to its own license.
