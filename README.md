# Winlator32

**Experimental ARM32 port of [Winlator](https://github.com/brunodev85/winlator) for 32-bit Android devices.**

The target is Android's `armeabi-v7a` userspace, including devices with ARMv8-capable CPUs that ship a 32-bit Android runtime. The first target device is the Infinix Smart 9.

> **Development status:** the current milestone adds an ARMv7 APK build scaffold. It is not yet a functional Windows EXE runner. Box86, an ARM32-compatible 32-bit Wine runtime, and their root filesystem packages still need to be ported and tested.

## Port status

| Component | ARM32 status |
|---|---|
| Android APK ABI | Build target: `armeabi-v7a` |
| Winlator JNI library | Included in ARM32 build |
| VirGL / Gladio | Included as initial generic graphics paths; device validation pending |
| Vortek / Adreno tools | Excluded from ARM32 build; current upstream implementation is ARM64-only |
| MIDI / FluidSynth | Temporarily disabled with a JNI shim until ARM32 dependencies are built |
| Box64 | Not used on the 32-bit Android app process |
| Box86 | Planned; not integrated yet |
| Wine x86 32-bit | Planned; not integrated yet |
| Windows EXE execution | Not ready |

See [docs/ARM32-PORT.md](docs/ARM32-PORT.md) for technical details and remaining work.

## Build

Clone the repository with its pinned submodules:

```bash
git clone --recurse-submodules https://github.com/khalilxmodz-stack/Winlator32.git
cd Winlator32
tools/prepare-app-arm32.sh
cd app
./gradlew assembleDebug
```

The debug APK is generated at `app/app/build/outputs/apk/debug/app-debug.apk`.

GitHub Actions also builds and verifies an ARM32 debug APK on pushes to `main`. Successful builds publish a `Winlator32-armv7a-debug` artifact in the workflow run.

## Upstream and credits

Winlator32 is based on [brunodev85/winlator](https://github.com/brunodev85/winlator) and its application source submodule. Thanks to the upstream maintainers and the developers of:

- [Box86 / Box64](https://github.com/ptitSeb/box86)
- [Wine](https://www.winehq.org/)
- [Mesa](https://www.mesa3d.org/)
- [DXVK](https://github.com/doitsujin/dxvk)
- [VKD3D](https://gitlab.winehq.org/wine/vkd3d)
- [GLIBC patches](https://github.com/termux-pacman/glibc-packages)

The upstream license and third-party license notices are retained in this repository. Each component remains subject to its own license.
