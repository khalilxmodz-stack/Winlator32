#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_REPO_DIR="$ROOT_DIR/app"
APP_MODULE_DIR="$APP_REPO_DIR/app"

if [[ ! -f "$APP_REPO_DIR/gradlew" || ! -f "$APP_MODULE_DIR/build.gradle" || ! -f "$APP_MODULE_DIR/src/main/cpp/CMakeLists.txt" ]]; then
  echo "ERROR: app submodule is missing. Run: git submodule update --init --recursive" >&2
  exit 1
fi

mkdir -p "$APP_MODULE_DIR/src/main/cpp/midihandler"
cp "$ROOT_DIR/patches/arm32/midihandler_stub.c" "$APP_MODULE_DIR/src/main/cpp/midihandler/midihandler_stub.c"

python3 - "$APP_MODULE_DIR" <<'PY'
from pathlib import Path
import sys

app = Path(sys.argv[1])

def replace_once(path: Path, old: str, new: str) -> None:
    source = path.read_text(encoding="utf-8")
    if new and new in source:
        print(f"Already patched: {path.relative_to(app)}")
        return
    if not new and old not in source:
        print(f"Already removed: {path.relative_to(app)}")
        return
    count = source.count(old)
    if count != 1:
        raise SystemExit(
            f"Refusing to patch {path.relative_to(app)}: expected exactly one "
            f"match, found {count}. The pinned upstream submodule may have changed."
        )
    path.write_text(source.replace(old, new, 1), encoding="utf-8")
    print(f"Patched: {path.relative_to(app)}")

replace_once(
    app / "build.gradle",
    '''        versionName "11.3"
    }

    buildTypes {''',
    '''        versionName "11.3"

        // Winlator32: target Android's 32-bit ARM userspace.
        ndk {
            abiFilters 'armeabi-v7a'
        }
    }

    buildTypes {'''
)
replace_once(
    app / "build.gradle",
    '''            ndk {
                abiFilters 'arm64-v8a'
            }
''',
    ''
)
replace_once(
    app / "src/main/cpp/CMakeLists.txt",
    '''cmake_minimum_required(VERSION 3.22.1)

add_subdirectory(winlator)
add_subdirectory(vortekrenderer)
add_subdirectory(virglrenderer)
add_subdirectory(midihandler)
add_subdirectory(libadrenotools)
add_subdirectory(gladiorenderer)''',
    '''cmake_minimum_required(VERSION 3.22.1)

add_subdirectory(winlator)
add_subdirectory(virglrenderer)
add_subdirectory(gladiorenderer)

if(CMAKE_ANDROID_ARCH_ABI STREQUAL "arm64-v8a")
    add_subdirectory(libadrenotools)
    add_subdirectory(vortekrenderer)
    add_subdirectory(midihandler)
else()
    # Temporary JNI shim; ARM32 FluidSynth/Oboe builds are not included yet.
    add_library(midihandler SHARED midihandler/midihandler_stub.c)
    target_link_libraries(midihandler log)
endif()'''
)

graphics = app / "src/main/java/com/winlator/container/GraphicsDrivers.java"
g = graphics.read_text(encoding="utf-8")

def replace_graphics(old: str, new: str, label: str) -> None:
    global g
    if new in g:
        print(f"Already patched GraphicsDrivers: {label}")
        return
    if g.count(old) != 1:
        raise SystemExit(f"Refusing GraphicsDrivers patch ({label}): expected one match, found {g.count(old)}")
    g = g.replace(old, new, 1)

replace_graphics(
    '''    public static final String TURNIP = "turnip";
    public static final String VORTEK = "vortek";''',
    '''    public static final String NONE = "none";
    public static final String TURNIP = "turnip";
    public static final String VORTEK = "vortek";''',
    "NONE constant"
)
replace_graphics(
    '    public static final String DEFAULT_VULKAN_DRIVER = VORTEK;',
    '    public static final String DEFAULT_VULKAN_DRIVER = android.os.Process.is64Bit() ? VORTEK : NONE;',
    "32-bit default Vulkan driver"
)
replace_graphics(
    '''            case TURNIP: return "Turnip";
            case VORTEK: return "Vortek";''',
    '''            case NONE: return "None";
            case TURNIP: return "Turnip";
            case VORTEK: return "Vortek";''',
    "None display name"
)
replace_graphics(
    'return identifier != null && (identifier.equals(TURNIP) || identifier.equals(VORTEK));',
    'return identifier != null && (identifier.equals(NONE) || identifier.equals(TURNIP) || identifier.equals(VORTEK));',
    "Vulkan driver predicate"
)
replace_graphics(
    '''        if (apiName.equalsIgnoreCase("VULKAN")) {
            return new String[]{getName(TURNIP), getName(VORTEK)};
        }''',
    '''        if (apiName.equalsIgnoreCase("VULKAN")) {
            if (!android.os.Process.is64Bit()) return new String[]{getName(NONE)};
            return new String[]{getName(TURNIP), getName(VORTEK)};
        }''',
    "32-bit Vulkan choices"
)
replace_graphics(
    '''        if (graphicsDriver.contains(",")) {
            return graphicsDriver.split(",");
        }''',
    '''        if (graphicsDriver.contains(",")) {
            String[] identifiers = graphicsDriver.split(",");
            if (!android.os.Process.is64Bit()) identifiers[0] = NONE;
            return identifiers;
        }''',
    "saved dual-driver compatibility"
)
replace_graphics(
    '''            if (isVulkanDriver(graphicsDriver)) {
                return new String[]{graphicsDriver, DEFAULT_OPENGL_DRIVER};
            }''',
    '''            if (isVulkanDriver(graphicsDriver)) {
                return new String[]{android.os.Process.is64Bit() ? graphicsDriver : NONE, DEFAULT_OPENGL_DRIVER};
            }''',
    "saved single Vulkan driver compatibility"
)
replace_graphics(
    '''    public static String getDefaultDriver(Context context) {
        return GPUHelper.getAdrenoModelId(context) > 0 ? GraphicsDrivers.TURNIP+","+GraphicsDrivers.DEFAULT_OPENGL_DRIVER : GraphicsDrivers.VORTEK+","+GraphicsDrivers.DEFAULT_OPENGL_DRIVER;
    }''',
    '''    public static String getDefaultDriver(Context context) {
        if (!android.os.Process.is64Bit()) return NONE+","+DEFAULT_OPENGL_DRIVER;
        return GPUHelper.getAdrenoModelId(context) > 0 ? GraphicsDrivers.TURNIP+","+GraphicsDrivers.DEFAULT_OPENGL_DRIVER : GraphicsDrivers.VORTEK+","+GraphicsDrivers.DEFAULT_OPENGL_DRIVER;
    }''',
    "32-bit default container driver"
)

graphics.write_text(g, encoding="utf-8")
print("Patched: src/main/java/com/winlator/container/GraphicsDrivers.java")
PY

echo "Winlator32 ARM32 source preparation complete."
