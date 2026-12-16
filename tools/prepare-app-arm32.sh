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
    app / "build.gradle",
    '''        minSdkVersion 26''',
    '''        minSdkVersion 31'''
)

replace_once(
    app / "build.gradle",
    '''    defaultConfig {''',
    '''    // Wine32 RootFS archives are already zstd-compressed; do not deflate them again.
    androidResources {
        noCompress += ['tzst']
    }

    defaultConfig {'''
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


# Add Box86 as the native ARM32 x86 execution component.
replace_once(
    app / "src/main/java/com/winlator/core/GeneralComponents.java",
    '''    public enum Type {
        BOX64, TURNIP, DXVK, VKD3D, WINED3D, SOUNDFONT, ADRENOTOOLS_DRIVER;''',
    '''    public enum Type {
        BOX86, BOX64, TURNIP, DXVK, VKD3D, WINED3D, SOUNDFONT, ADRENOTOOLS_DRIVER;'''
)
replace_once(
    app / "src/main/java/com/winlator/core/GeneralComponents.java",
    '''            switch (this) {
                case BOX64:
                    return "Box64";''',
    '''            switch (this) {
                case BOX86:
                    return "Box86";
                case BOX64:
                    return "Box64";'''
)
replace_once(
    app / "src/main/java/com/winlator/core/GeneralComponents.java",
    '''            switch (this) {
                case BOX64:
                    return "box64";''',
    '''            switch (this) {
                case BOX86:
                    return "box86";
                case BOX64:
                    return "box64";'''
)
replace_once(
    app / "src/main/java/com/winlator/core/GeneralComponents.java",
    '''                     this == Type.VKD3D ||
                     this == Type.BOX64) {''',
    '''                     this == Type.VKD3D ||
                     this == Type.BOX64 ||
                     this == Type.BOX86) {'''
)
replace_once(
    app / "src/main/java/com/winlator/core/GeneralComponents.java",
    '''            return this == BOX64 || this == TURNIP || this == DXVK || this == VKD3D || this == WINED3D;''',
    '''            return this == BOX86 || this == BOX64 || this == TURNIP || this == DXVK || this == VKD3D || this == WINED3D;'''
)
replace_once(
    app / "src/main/java/com/winlator/core/GeneralComponents.java",
    '''        switch (type) {
            case BOX64:
                items = new String[]{DefaultVersion.BOX64};''',
    '''        switch (type) {
            case BOX86:
                items = new String[]{DefaultVersion.BOX86};
                break;
            case BOX64:
                items = new String[]{DefaultVersion.BOX64};'''
)

replace_once(
    app / "src/main/java/com/winlator/core/DefaultVersion.java",
    '''    public static final String BOX64 = "0.4.4";''',
    '''    public static final String BOX86 = "0.3.9";
    public static final String BOX64 = "0.4.4";'''
)
replace_once(
    app / "src/main/java/com/winlator/core/DefaultVersion.java",
    '''        switch (name.toUpperCase(Locale.ENGLISH)) {
            case "BOX64": return BOX64;''',
    '''        switch (name.toUpperCase(Locale.ENGLISH)) {
            case "BOX86": return BOX86;
            case "BOX64": return BOX64;'''
)

replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '''            extractBox64File();
            copyDefaultBox64RCFile();''',
    '''            extractBox86File();
            copyDefaultBox86RCFile();'''
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '''        addBox64EnvVars(envVars);''',
    '''        addBox86EnvVars(envVars);'''
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '''        envVars.put("LD_LIBRARY_PATH", rootFS.getLibDir().getPath());''',
    ''
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '''        envVars.put("BOX64_LD_LIBRARY_PATH", rootDir+"/lib/x86_64-linux-gnu");''',
    '''        envVars.put("BOX86_LD_LIBRARY_PATH", rootDir+"/usr/lib/box86-i386-linux-gnu:"+rootDir+"/usr/lib/i386-linux-gnu:"+rootDir+"/lib/i386-linux-gnu");'''
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '''        String command = rootDir+"/usr/local/bin/box64 "+guestExecutable;''',
    '''        String command = rootDir+"/usr/local/bin/box86 "+guestExecutable;'''
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '''private void extractBox64File() {
        Context context = environment.getContext();
        SharedPreferences preferences = PreferenceManager.getDefaultSharedPreferences(context);
        String box64Version = preferences.getString("box64_version", DefaultVersion.BOX64);
        String currentBox64Version = preferences.getString("current_box64_version", "");

        if (!box64Version.equals(currentBox64Version)) {
            GeneralComponents.extractFile(GeneralComponents.Type.BOX64, context, box64Version, DefaultVersion.BOX64);
            preferences.edit().putString("current_box64_version", box64Version).apply();
        }
    }''',
    '''private void extractBox86File() {
        Context context = environment.getContext();
        SharedPreferences preferences = PreferenceManager.getDefaultSharedPreferences(context);
        String box86Version = preferences.getString("box86_version", DefaultVersion.BOX86);
        String currentBox86Version = preferences.getString("current_box86_version", "");

        if (!box86Version.equals(currentBox86Version)) {
            GeneralComponents.extractFile(GeneralComponents.Type.BOX86, context, box86Version, DefaultVersion.BOX86);
            preferences.edit().putString("current_box86_version", box86Version).apply();
        }
    }'''
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '''private void copyDefaultBox64RCFile() {
        Context context = environment.getContext();
        RootFS rootFS = environment.getRootFS();
        FileUtils.copy(context, "box64/default.box64rc", new File(rootFS.getRootDir(), "/etc/config.box64rc"));
    }''',
    '''private void copyDefaultBox86RCFile() {
        Context context = environment.getContext();
        RootFS rootFS = environment.getRootFS();
        FileUtils.copy(context, "box86/default.box86rc", new File(rootFS.getRootDir(), "/etc/box86.box86rc"));
    }'''
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '''private void addBox64EnvVars(EnvVars envVars) {
        Context context = environment.getContext();
        RootFS rootFS = environment.getRootFS();
        SharedPreferences preferences = PreferenceManager.getDefaultSharedPreferences(context);
        int box64Logs = preferences.getInt("box64_logs", 0);
        boolean saveToFile = preferences.getBoolean("save_logs_to_file", false);

        envVars.put("BOX64_NOBANNER", box64Logs >= 1 ? "0" : "1");
        envVars.put("BOX64_DYNAREC", "1");
        envVars.put("BOX64_DYNACACHE", "0");
        envVars.put("BOX64_DYNAREC_NOHOSTEXT", "lrcpc2");

        if (box64Logs >= 1) {
            envVars.put("BOX64_LOG", "1");
            envVars.put("BOX64_DYNAREC_MISSING", "1");

            if (box64Logs == 2) {
                envVars.put("BOX64_SHOWSEGV", "1");
                envVars.put("BOX64_DLSYM_ERROR", "1");
                envVars.put("BOX64_TRACE_FILE", "stderr");

                if (saveToFile) {
                    File parent = (new File(preferences.getString("log_file", LogView.getLogFile().getPath()))).getParentFile();
                    if (parent != null && parent.isDirectory()) {
                        File traceDir = new File(parent, "trace");
                        if (!traceDir.isDirectory()) traceDir.mkdirs();
                        FileUtils.clear(traceDir);

                        envVars.put("BOX64_TRACE_FILE", traceDir+"/box64-%pid.txt");
                    }
                }
            }
        }

        envVars.putAll(Box64PresetManager.getEnvVars(context, box64Preset));

        File box64RCFile = new File(rootFS.getRootDir(), "/etc/config.box64rc");
        envVars.put("BOX64_RCFILE", box64RCFile.getPath());
    }''',
    '''private void addBox86EnvVars(EnvVars envVars) {
        Context context = environment.getContext();
        RootFS rootFS = environment.getRootFS();
        SharedPreferences preferences = PreferenceManager.getDefaultSharedPreferences(context);
        int box86Logs = preferences.getInt("box64_logs", 0);
        boolean saveToFile = preferences.getBoolean("save_logs_to_file", false);

        envVars.put("BOX86_NOBANNER", box86Logs >= 1 ? "0" : "1");
        envVars.put("BOX86_DYNAREC", "1");
        // Surface Wine loader / DirectDraw warnings in the existing debug log when enabled.
        envVars.put("WINEDEBUG", box86Logs >= 1 ? "+err,+warn" : "-all");

        if (box86Logs >= 1) {
            envVars.put("BOX86_LOG", "1");
            envVars.put("BOX86_DYNAREC_MISSING", "1");

            if (box86Logs == 2) {
                envVars.put("BOX86_SHOWSEGV", "1");
                envVars.put("BOX86_TRACE_FILE", "stderr");

                if (saveToFile) {
                    File parent = (new File(preferences.getString("log_file", LogView.getLogFile().getPath()))).getParentFile();
                    if (parent != null && parent.isDirectory()) {
                        File traceDir = new File(parent, "trace");
                        if (!traceDir.isDirectory()) traceDir.mkdirs();
                        FileUtils.clear(traceDir);
                        envVars.put("BOX86_TRACE_FILE", traceDir+"/box86-%pid.txt");
                    }
                }
            }
        }

        File box86RCFile = new File(rootFS.getRootDir(), "/etc/box86.box86rc");
        envVars.put("BOX86_RCFILE", box86RCFile.getPath());
    }'''
)

replace_once(
    app / "src/main/java/com/winlator/widget/FrameRating.java",
    '''import com.winlator.box64.Box64Utils;
''',
    ''''''
)
replace_once(
    app / "src/main/java/com/winlator/widget/FrameRating.java",
    '''cpuInfo = "Box64 v"+ Box64Utils.extractBinVersion(cpuPanel.getContext());''',
    '''cpuInfo = "Box86 ARM32";'''
)

replace_once(
    app / "src/main/java/com/winlator/SettingsFragment.java",
    '''        final Spinner sBox64Version = view.findViewById(R.id.SBox64Version);
        String box64Version = preferences.getString("box64_version", null);
        GeneralComponents.initViews(GeneralComponents.Type.BOX64, view.findViewById(R.id.Box64Toolbox), sBox64Version, box64Version, DefaultVersion.BOX64);''',
    '''        final Spinner sBox86Version = view.findViewById(R.id.SBox86Version);
        String box86Version = preferences.getString("box86_version", null);
        GeneralComponents.initViews(GeneralComponents.Type.BOX86, view.findViewById(R.id.Box86Toolbox), sBox86Version, box86Version, DefaultVersion.BOX86);'''
)
replace_once(
    app / "src/main/java/com/winlator/SettingsFragment.java",
    '''            editor.putString("box64_version", StringUtils.parseIdentifier(sBox64Version.getSelectedItem()));''',
    '''            editor.putString("box86_version", StringUtils.parseIdentifier(sBox86Version.getSelectedItem()));'''
)
replace_once(
    app / "src/main/java/com/winlator/SettingsFragment.java",
    '''        editor.putString("box64_version", DefaultVersion.BOX64);
        editor.remove("current_box64_version");''',
    '''        editor.putString("box86_version", DefaultVersion.BOX86);
        editor.remove("current_box86_version");'''
)

replace_once(
    app / "src/main/res/layout/settings_fragment.xml",
    '''android:text="@string/box64_version"''',
    '''android:text="@string/box86_version"'''
)
replace_once(
    app / "src/main/res/layout/settings_fragment.xml",
    '''android:id="@+id/SBox64Version"''',
    '''android:id="@+id/SBox86Version"'''
)
replace_once(
    app / "src/main/res/layout/settings_fragment.xml",
    '''android:id="@+id/Box64Toolbox"''',
    '''android:id="@+id/Box86Toolbox"'''
)
replace_once(
    app / "src/main/res/layout/settings_fragment.xml",
    '''                        android:id="@+id/Box86Toolbox">''',
    '''                        android:id="@+id/Box86Toolbox"
                        android:visibility="gone">'''
)
replace_once(
    app / "src/main/res/layout/settings_fragment.xml",
    '''android:text="@string/box64_preset"''',
    '''android:text="@string/box64_preset"
                        android:visibility="gone"'''
)
replace_once(
    app / "src/main/res/layout/settings_fragment.xml",
    '''                        android:orientation="horizontal"
                        android:gravity="center_vertical">

                        <Spinner
                            style="@style/ComboBox"
                            android:id="@+id/SBox64Preset"''',
    '''                        android:orientation="horizontal"
                        android:gravity="center_vertical"
                        android:visibility="gone">

                        <Spinner
                            style="@style/ComboBox"
                            android:id="@+id/SBox64Preset"'''
)
replace_once(
    app / "src/main/res/values/strings.xml",
    '''    <string name="box64" translatable="false">Box64</string>''',
    '''    <string name="box86" translatable="false">Box86</string>
    <string name="box86_version">Box86 Version</string>
    <string name="box64" translatable="false">Box64</string>'''
)
replace_once(
    app / "src/main/res/values/strings.xml",
    '''    <string name="box64_logs">Box64 Logs</string>''',
    '''    <string name="box64_logs">Box86 Logs</string>'''
)
graphics.write_text(g, encoding="utf-8")
print("Patched: src/main/java/com/winlator/container/GraphicsDrivers.java and Box86 runtime integration")

PY

echo "Winlator32 ARM32 source preparation complete."


# Add a genuine 32-bit x86 Wine runtime and configure a Win32-only prefix.
python3 - "$APP_MODULE_DIR" <<'PY'
from pathlib import Path
import sys

app = Path(sys.argv[1])

def replace_once(path: Path, old: str, new: str, label: str) -> None:
    source = path.read_text(encoding="utf-8")
    if new in source:
        print(f"Already patched: {label}")
        return
    count = source.count(old)
    if count != 1:
        raise SystemExit(
            f"Refusing ARM32 Wine32 patch ({label}): expected exactly one match, found {count}"
        )
    path.write_text(source.replace(old, new, 1), encoding="utf-8")
    print(f"Patched: {label}")

replace_once(
    app / "src/main/java/com/winlator/xenvironment/RootFS.java",
    '    private String winePath = "/opt/wine";',
    '    private String winePath = "/usr";',
    "RootFS default Wine path"
)

replace_once(
    app / "src/main/java/com/winlator/xenvironment/RootFSInstaller.java",
    '    public static final byte LATEST_VERSION = 24; // TODO increment it on rootfs update',
    '    public static final byte LATEST_VERSION = 25; // Winlator32: Wine32 i386 overlay',
    "RootFS version"
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/RootFSInstaller.java",
    '    public static final byte UPDATE_WINEPREFIX_VERSION = 16; // set it if main wine version change',
    '    public static final byte UPDATE_WINEPREFIX_VERSION = 25; // Recreate prefixes for 32-bit Wine',
    "Wine prefix migration version"
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/RootFSInstaller.java",
    '''            if (success) {
                rootFS.createRFSVersionFile(LATEST_VERSION);
                resetContainerRFSVersions(activity);
            }
            else AppUtils.showToast(activity, R.string.unable_to_install_system_files);''',
    '''            if (success) {
                // Keep the upstream RootFS and overlay it with the pinned i386 Wine runtime.
                success = TarCompressorUtils.extract(
                        TarCompressorUtils.Type.ZSTD, activity, "wine32/rootfs-i386.tzst", rootDir);
            }

            if (success) {
                rootFS.createRFSVersionFile(LATEST_VERSION);
                resetContainerRFSVersions(activity);
            }
            else AppUtils.showToast(activity, R.string.unable_to_install_system_files);''',
    "Install Wine32 overlay after upstream RootFS"
)

replace_once(
    app / "src/main/java/com/winlator/core/WineInfo.java",
    '    public static final String MAIN_WINE_VERSION = "10.10";',
    '    public static final String MAIN_WINE_VERSION = "5.0.3";',
    "Main Wine version"
)
replace_once(
    app / "src/main/java/com/winlator/core/WineInfo.java",
    '''    public static boolean isMainWineVersion(String wineVersion) {
        return wineVersion == null ||wineVersion.equals(MAIN_WINE_INFO.identifier());
    }''',
    '''    public static boolean isMainWineVersion(String wineVersion) {
        // Older Winlator32 installations stored the upstream Wine 10.10 identifier.
        return wineVersion == null ||
                wineVersion.equals(MAIN_WINE_INFO.identifier()) ||
                wineVersion.equals("wine-10.10-custom");
    }''',
    "Legacy main Wine identifier compatibility"
)

replace_once(
    app / "src/main/java/com/winlator/core/DefaultVersion.java",
    '    public static final String WINED3D = WineInfo.MAIN_WINE_VERSION;',
    '    public static final String WINED3D = "10.10"; // Component package version remains independent of Wine32',
    "Keep WineD3D component package version independent"
)

replace_once(
    app / "src/main/java/com/winlator/container/ContainerManager.java",
    '''    private boolean extractContainerPatternFile(String wineVersion, File containerDir) {
        if (WineInfo.isMainWineVersion(wineVersion)) {
            boolean result = TarCompressorUtils.extract(TarCompressorUtils.Type.ZSTD, context, "container_pattern.tzst", containerDir);

            if (result) {
                try {
                    JSONObject commonDlls = new JSONObject(FileUtils.readString(context, "common_dlls.json"));
                    copyCommonDlls("x86_64-windows", "system32", commonDlls, containerDir);
                    copyCommonDlls("i386-windows", "syswow64", commonDlls, containerDir);
                }
                catch (JSONException e) {
                    return false;
                }
            }

            return result;
        }
        else {
            File installedWineDir = RootFS.find(context).getInstalledWineDir();
            WineInfo wineInfo = WineInfo.fromIdentifier(context, wineVersion);
            File file = new File(installedWineDir, "container-pattern-"+wineInfo.fullVersion()+".tzst");
            return TarCompressorUtils.extract(TarCompressorUtils.Type.ZSTD, file, containerDir);
        }
    }''',
    '''    private boolean extractContainerPatternFile(String wineVersion, File containerDir) {
        if (WineInfo.isMainWineVersion(wineVersion)) {
            // A 32-bit-only prefix must not reuse the upstream 64-bit system32/syswow64 template.
            File prefixDir = new File(containerDir, ".wine");
            File driveC = new File(prefixDir, "drive_c");
            File system32 = new File(driveC, "windows/system32");
            File users = new File(driveC, "users/xuser");
            if (!system32.mkdirs() && !system32.isDirectory()) return false;
            if (!users.mkdirs() && !users.isDirectory()) return false;
            new File(driveC, "users/Public").mkdirs();
            return true;
        }
        else {
            File installedWineDir = RootFS.find(context).getInstalledWineDir();
            WineInfo wineInfo = WineInfo.fromIdentifier(context, wineVersion);
            File file = new File(installedWineDir, "container-pattern-"+wineInfo.fullVersion()+".tzst");
            return TarCompressorUtils.extract(TarCompressorUtils.Type.ZSTD, file, containerDir);
        }
    }''',
    "Create clean Win32 prefix instead of using a WoW64 template"
)

replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '        envVars.put("PATH", rootDir+rootFS.getWinePath()+"/bin:"+rootDir+"/usr/local/bin:"+rootDir+"/usr/bin");',
    '        envVars.put("PATH", rootDir+"/usr/local/bin:"+rootDir+"/usr/lib/wine:"+rootDir+rootFS.getWinePath()+"/bin:"+rootDir+"/usr/bin");',
    "Wine32 executable search path"
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '        envVars.put("BOX86_LD_LIBRARY_PATH", rootDir+"/usr/lib/box86-i386-linux-gnu:"+rootDir+"/usr/lib/i386-linux-gnu:"+rootDir+"/lib/i386-linux-gnu");',
    '''        String wine32LibPath = rootDir+"/usr/lib/box86-i386-linux-gnu:"+rootDir+"/lib/i386-linux-gnu:"+rootDir+"/usr/lib/i386-linux-gnu:"+rootDir+"/usr/lib/i386-linux-gnu/wine";
        envVars.put("BOX86_LD_LIBRARY_PATH", wine32LibPath);
        envVars.put("WINEARCH", "win32");
        envVars.put("WINELOADER", rootDir+"/usr/lib/wine/wine");
        envVars.put("WINESERVER", rootDir+"/usr/lib/wine/wineserver32");
        envVars.put("WINEPREFIX", rootDir+RootFS.WINEPREFIX);''',
    "Wine32 loader and i386 library environment"
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '        String command = rootDir+"/usr/local/bin/box86 "+guestExecutable;',
    '''        String wineCommand = guestExecutable;
        if (wineCommand != null && (wineCommand.equals("wine") || wineCommand.startsWith("wine "))) {
            wineCommand = rootDir+"/usr/lib/wine/wine"+wineCommand.substring(4);
        }
        String command = rootDir+"/usr/local/bin/box86 "+wineCommand;''',
    "Launch the actual ELF32 Wine loader through Box86"
)

replace_once(
    app / "src/main/java/com/winlator/core/ProcessHelper.java",
    '        catch (Exception e) {}',
    '        catch (Exception e) { e.printStackTrace(); }',
    "Do not silently hide process startup failures"
)

replace_once(
    app / "src/main/java/com/winlator/core/WineInstaller.java",
    '''        final boolean is64Bit = (wineBin64.isFile() && ElfHelper.is64Bit(wineBin64)) || ElfHelper.is64Bit(wineBin);
        if (!is64Bit) {
            callback.call(null);
            return;
        }

        RootFS rootFS = RootFS.find(context);
        File rootDir = rootFS.getRootDir();
        String wineBinPath = wineBin64.isFile() ? wineBin64.getPath() : wineBin.getPath();''',
    '''        // ARM32 Android can only launch i386 Wine through Box86.
        final boolean is64Bit = ElfHelper.is64Bit(wineBin);
        if (is64Bit) {
            callback.call(null);
            return;
        }

        RootFS rootFS = RootFS.find(context);
        File rootDir = rootFS.getRootDir();
        String wineBinPath = wineBin.getPath();''',
    "Allow imported 32-bit Wine and reject x86_64 Wine"
)

# Give the large Android asset-processing task enough heap.
gradle_properties = app.parent / "gradle.properties"
gradle_text = gradle_properties.read_text(encoding="utf-8") if gradle_properties.exists() else ""
memory_setting = "org.gradle.jvmargs=-Xmx4g -XX:MaxMetaspaceSize=1g -Dfile.encoding=UTF-8"
if "org.gradle.jvmargs=" in gradle_text:
    import re
    gradle_text = re.sub(r"(?m)^org\.gradle\.jvmargs=.*$", memory_setting, gradle_text)
else:
    gradle_text = gradle_text.rstrip() + "\n" + memory_setting + "\n"
gradle_properties.write_text(gradle_text, encoding="utf-8")
print("Configured 4 GiB Gradle heap and disabled redundant .tzst asset compression.")

print("Winlator32 Wine32 source preparation complete.")
PY

