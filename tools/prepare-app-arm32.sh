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


# Harden ARM32 first-start diagnostics and hide the unusable Vulkan selector.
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
        raise SystemExit(f"Refusing ARM32 startup patch ({label}): expected exactly one match, found {count}")
    path.write_text(source.replace(old, new, 1), encoding="utf-8")
    print(f"Patched: {label}")

replace_once(
    app / "src/main/java/com/winlator/container/GraphicsDriverPicker.java",
    '''        String[] identifiers = GraphicsDrivers.parseIdentifiers(selectedGraphicsDriver);
        KeyValueSet[] configs = GraphicsDrivers.parseConfigs(selectedGraphicsDriver, graphicsDriverConfig);

        final String[] apiNames = {"Vulkan", "OpenGL"};
        for (int i = 0; i < apiNames.length; i++) {''',
    '''        String[] identifiers = GraphicsDrivers.parseIdentifiers(selectedGraphicsDriver);
        KeyValueSet[] configs = GraphicsDrivers.parseConfigs(selectedGraphicsDriver, graphicsDriverConfig);
        final boolean arm32 = !android.os.Process.is64Bit();

        if (arm32) {
            android.widget.TextView status = new android.widget.TextView(context);
            status.setText("Vulkan is disabled in this 32-bit build. OpenGL will be used.");
            status.setTextSize(12);
            status.setEnabled(false);
            container.addView(status);
        }

        final String[] apiNames = {"Vulkan", "OpenGL"};
        for (int i = 0; i < apiNames.length; i++) {
            if (arm32 && i == 0) continue;''',
    "Explain Vulkan unavailability and hide its inactive selector"
)

replace_once(
    app / "src/main/java/com/winlator/container/GraphicsDriverPicker.java",
    '''    public String getGraphicsDriver() {
        StringBuilder graphicsDriver = new StringBuilder();
        for (int i = 0; i < container.getChildCount(); i++) {
            TaggedSelectionBox taggedSelectionBox = (TaggedSelectionBox)container.getChildAt(i);
            if (graphicsDriver.length() > 0) graphicsDriver.append(',');
            graphicsDriver.append(StringUtils.parseIdentifier(taggedSelectionBox.getSelectedItem()));
        }
        return graphicsDriver.toString();
    }''',
    '''    public String getGraphicsDriver() {
        if (!android.os.Process.is64Bit()) {
            for (int i = 0; i < container.getChildCount(); i++) {
                View child = container.getChildAt(i);
                if (child instanceof TaggedSelectionBox) {
                    TaggedSelectionBox selection = (TaggedSelectionBox)child;
                    return GraphicsDrivers.NONE+","+StringUtils.parseIdentifier(selection.getSelectedItem());
                }
            }
            return GraphicsDrivers.NONE+","+GraphicsDrivers.DEFAULT_OPENGL_DRIVER;
        }

        StringBuilder graphicsDriver = new StringBuilder();
        for (int i = 0; i < container.getChildCount(); i++) {
            View child = container.getChildAt(i);
            if (!(child instanceof TaggedSelectionBox)) continue;
            TaggedSelectionBox taggedSelectionBox = (TaggedSelectionBox)child;
            if (graphicsDriver.length() > 0) graphicsDriver.append(',');
            graphicsDriver.append(StringUtils.parseIdentifier(taggedSelectionBox.getSelectedItem()));
        }
        return graphicsDriver.toString();
    }''',
    "Persist OpenGL-only graphics settings safely on ARM32"
)

replace_once(
    app / "src/main/java/com/winlator/container/GraphicsDriverPicker.java",
    '''    public String getGraphicsDriverConfig() {
        StringBuilder graphicsDriverConfig = new StringBuilder();
        for (int i = 0; i < container.getChildCount(); i++) {
            TaggedSelectionBox taggedSelectionBox = (TaggedSelectionBox)container.getChildAt(i);
            if (graphicsDriverConfig.length() > 0) graphicsDriverConfig.append('|');
            graphicsDriverConfig.append(taggedSelectionBox.getTag().toString());
        }
        return graphicsDriverConfig.toString();
    }''',
    '''    public String getGraphicsDriverConfig() {
        if (!android.os.Process.is64Bit()) {
            for (int i = 0; i < container.getChildCount(); i++) {
                View child = container.getChildAt(i);
                if (child instanceof TaggedSelectionBox) {
                    return "|"+((TaggedSelectionBox)child).getTag().toString();
                }
            }
            return "|";
        }

        StringBuilder graphicsDriverConfig = new StringBuilder();
        for (int i = 0; i < container.getChildCount(); i++) {
            View child = container.getChildAt(i);
            if (!(child instanceof TaggedSelectionBox)) continue;
            TaggedSelectionBox taggedSelectionBox = (TaggedSelectionBox)child;
            if (graphicsDriverConfig.length() > 0) graphicsDriverConfig.append('|');
            graphicsDriverConfig.append(taggedSelectionBox.getTag().toString());
        }
        return graphicsDriverConfig.toString();
    }''',
    "Keep ARM32 OpenGL configuration aligned with its driver identifier"
)

replace_once(
    app / "src/main/java/com/winlator/core/ProcessHelper.java",
    '''            for (String name : envVars) environment.put(name, envVars.get(name));''',
    '''            if (envVars != null) {
                for (String name : envVars) environment.put(name, envVars.get(name));
            }''',
    "Allow guest process launch without a nullable environment crash"
)

replace_once(
    app / "src/main/java/com/winlator/core/ProcessHelper.java",
    '            ProcessBuilder processBuilder = (new ProcessBuilder(splitCommand(command))).directory(workingDir);',
    '''            ArrayList<Integer> childPidsBefore = listChildPids();
            ProcessBuilder processBuilder = (new ProcessBuilder(splitCommand(command))).directory(workingDir);''',
    "Snapshot app child processes before launching the Box86 process"
)

replace_once(
    app / "src/main/java/com/winlator/core/ProcessHelper.java",
    '''            Field pidField = process.getClass().getDeclaredField("pid");
            pidField.setAccessible(true);
            pid = pidField.getInt(process);
            pidField.setAccessible(false);''',
    '''            try {
                Field pidField = process.getClass().getDeclaredField("pid");
                pidField.setAccessible(true);
                pid = pidField.getInt(process);
                pidField.setAccessible(false);
            }
            catch (Exception reflectionError) {
                // Some Android runtimes restrict access to ProcessImpl.pid.
                // Fall back to the app's /proc task children list.
                pid = findNewChildPid(childPidsBefore);
                if (pid <= 0) throw reflectionError;
            }''',
    "Use reflection with a /proc fallback to obtain the child process PID"
)

replace_once(
    app / "src/main/java/com/winlator/core/ProcessHelper.java",
    '''    private static void createDebugThread(final InputStream inputStream) {''',
    '''    private static ArrayList<Integer> listChildPids() {
        ArrayList<Integer> result = new ArrayList<>();
        File taskRoot = new File("/proc/"+Process.myPid()+"/task");
        File[] tasks = taskRoot.listFiles();
        if (tasks == null) return result;

        for (File task : tasks) {
            File childrenFile = new File(task, "children");
            try (BufferedReader reader = new BufferedReader(new FileReader(childrenFile))) {
                String line = reader.readLine();
                if (line == null || line.isEmpty()) continue;
                for (String value : line.trim().split("\\\\s+")) {
                    try {
                        int childPid = Integer.parseInt(value);
                        if (!result.contains(childPid)) result.add(childPid);
                    }
                    catch (NumberFormatException ignored) {}
                }
            }
            catch (IOException ignored) {}
        }
        return result;
    }

    private static int findNewChildPid(ArrayList<Integer> previousChildren) {
        for (int attempt = 0; attempt < 20; attempt++) {
            ArrayList<Integer> currentChildren = listChildPids();
            for (int childPid : currentChildren) {
                if (!previousChildren.contains(childPid)) return childPid;
            }
            try {
                Thread.sleep(5);
            }
            catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                return -1;
            }
        }
        return -1;
    }

    private static void createDebugThread(final InputStream inputStream) {''',
    "Add a safe Android /proc fallback for child process PID lookup"
)

replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '''            extractBox86File();
            copyDefaultBox86RCFile();
            pid = execGuestProgram();''',
    '''            extractBox86File();
            copyDefaultBox86RCFile();

            RootFS rootFS = environment.getRootFS();
            File box86Binary = new File(rootFS.getRootDir(), "/usr/local/bin/box86");
            File wineBinary = new File(rootFS.getRootDir(), "/usr/lib/wine/wine");
            File wineServerBinary = new File(rootFS.getRootDir(), "/usr/lib/wine/wineserver32");
            if (!box86Binary.isFile() || !wineBinary.isFile() || !wineServerBinary.isFile()) {
                android.util.Log.e("Winlator32", "ARM32 runtime is incomplete: box86="+box86Binary.isFile()+
                        ", wine="+wineBinary.isFile()+", wineserver="+wineServerBinary.isFile());
                if (terminationCallback != null) terminationCallback.call(127);
                return;
            }
            FileUtils.chmod(box86Binary, 0755);
            FileUtils.chmod(wineBinary, 0755);
            FileUtils.chmod(wineServerBinary, 0755);
            pid = execGuestProgram();''',
    "Validate and set executable permissions on the Box86/Wine runtime before launch"
)

replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    'int box86Logs = preferences.getInt("box64_logs", 0);',
    'int box86Logs = preferences.getInt("box64_logs", android.os.Process.is64Bit() ? 0 : 1);',
    "Enable useful Box86 diagnostics by default on ARM32"
)

replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    'boolean enableLogs = preferences.getBoolean("enable_wine_debug", false) || preferences.getInt("box64_logs", 0) >= 1;',
    'boolean enableLogs = preferences.getBoolean("enable_wine_debug", false) || preferences.getInt("box64_logs", android.os.Process.is64Bit() ? 0 : 1) >= 1;',
    "Keep Box86/Wine logs available on ARM32"
)

replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '''                    else finish();
                });
                return;''',
    '''                    else {
                        runOnUiThread(() -> {
                            preloaderDialog.closeOnUiThread();
                            android.util.Log.e("Winlator32", "Wine32 prefix initialization failed with exit code "+status);
                            if (debugDialog != null) {
                                new androidx.appcompat.app.AlertDialog.Builder(this)
                                        .setTitle("Winlator32 startup failed")
                                        .setMessage("Wine32 could not initialize this container (exit code "+status+"). Open Logs to inspect Box86 and Wine output.")
                                        .setPositiveButton("View logs", (dialog, which) -> debugDialog.show())
                                        .setNegativeButton("Back", (dialog, which) -> finish())
                                        .setCancelable(false)
                                        .show();
                            }
                            else finish();
                        });
                    }
                });
                return;''',
    "Show a useful Wine32 prefix initialization error instead of silently returning home"
)

replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '''        boolean enableWineDebug = preferences.getBoolean("enable_wine_debug", false);
        String wineDebugChannels = preferences.getString("wine_debug_channels", SettingsFragment.DEFAULT_WINE_DEBUG_CHANNELS);
        envVars.put("WINEDEBUG", enableWineDebug && !wineDebugChannels.isEmpty() ? "+"+wineDebugChannels.replace(",", ",+") : "-all");''',
    '''        boolean enableWineDebug = preferences.getBoolean("enable_wine_debug", false) ||
                (!android.os.Process.is64Bit() && preferences.getInt("box64_logs", 1) >= 1);
        String wineDebugChannels = preferences.getString("wine_debug_channels", SettingsFragment.DEFAULT_WINE_DEBUG_CHANNELS);
        envVars.put("WINEDEBUG", enableWineDebug && !wineDebugChannels.isEmpty() ? "+"+wineDebugChannels.replace(",", ",+") : "-all");''',
    "Expose Wine errors in the runtime log on ARM32"
)

replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '        guestProgramLauncherComponent.setTerminationCallback((status) -> exit());',
    '''        guestProgramLauncherComponent.setTerminationCallback((status) -> {
            if (status == 0) {
                runOnUiThread(() -> exit());
            }
            else {
                runOnUiThread(() -> {
                    android.util.Log.e("Winlator32", "Wine/Box86 guest process stopped with exit code "+status);
                    if (debugDialog != null) debugDialog.show();
                    else new androidx.appcompat.app.AlertDialog.Builder(this)
                            .setTitle("Wine/Box86 stopped")
                            .setMessage("The Windows environment stopped with exit code "+status+". Check the runtime log before trying again.")
                            .setPositiveButton("Close", (dialog, which) -> exit())
                            .show();
                });
            }
        });''',
    "Keep failed Wine/Box86 launches visible and open their runtime logs"
)

print("Winlator32 ARM32 startup hardening complete.")
PY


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
    '    public static final byte LATEST_VERSION = 26; // Winlator32: initialized Win32 prefixes',
    "RootFS version"
)
replace_once(
    app / "src/main/java/com/winlator/xenvironment/RootFSInstaller.java",
    '    public static final byte UPDATE_WINEPREFIX_VERSION = 16; // set it if main wine version change',
    '    public static final byte UPDATE_WINEPREFIX_VERSION = 26; // Reinitialize Win32 prefixes with wineboot',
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
    app / "src/main/java/com/winlator/container/Container.java",
    '    public static final String DEFAULT_DXWRAPPER = DXWrappers.DXVK;',
    '    public static final String DEFAULT_DXWRAPPER = DXWrappers.WINED3D;',
    "Use WineD3D by default because this ARM32 build has no Vulkan backend"
)

replace_once(
    app / "src/main/java/com/winlator/container/Container.java",
    '    public static final String DEFAULT_WINCOMPONENTS = "direct3d=1,directsound=1,directmusic=1,directshow=0,directplay=0,xaudio=1,vcrun2005=0,vcrun2010=1,wmdecoder=1";',
    '    public static final String DEFAULT_WINCOMPONENTS = "direct3d=0,directsound=0,directmusic=0,directshow=0,directplay=0,xaudio=0,vcrun2005=0,vcrun2010=0,wmdecoder=0";',
    "Start ARM32 containers with Wine built-ins instead of optional native DLL overrides"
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
            // Build a clean Win32 prefix skeleton; wineboot creates the real registry and system files.
            File prefixDir = new File(containerDir, ".wine");
            File driveC = new File(prefixDir, "drive_c");
            File windows = new File(driveC, "windows");
            File system32 = new File(windows, "system32");
            File syswow64 = new File(windows, "syswow64");
            File users = new File(driveC, "users/xuser");
            File dosdevices = new File(prefixDir, "dosdevices");
            File[] requiredDirs = new File[]{system32, syswow64, users, dosdevices};
            for (File directory : requiredDirs) {
                if (!directory.mkdirs() && !directory.isDirectory()) return false;
            }
            new File(driveC, "users/Public").mkdirs();
            new File(driveC, "ProgramData").mkdirs();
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
    app / "src/main/java/com/winlator/container/ContainerManager.java",
    '''            if (!extractContainerPatternFile(container.getWineVersion(), containerDir)) {
                FileUtils.delete(containerDir);
                return null;
            }

            container.saveData();''',
    '''            if (!extractContainerPatternFile(container.getWineVersion(), containerDir)) {
                FileUtils.delete(containerDir);
                return null;
            }

            // First launch must run wineboot before showing the container desktop.
            container.putExtra("wineprefixNeedsUpdate", "t");
            container.saveData();''',
    "Initialize every new Win32 prefix with wineboot on first launch"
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
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '''            this.graphicsDriver = GraphicsDrivers.parseIdentifiers(graphicsDriver);
            this.graphicsDriverConfig = GraphicsDrivers.parseConfigs(graphicsDriver, graphicsDriverConfig);
            this.dxwrapper = DXWrappers.parseIdentifier(dxwrapper);''',
    '''            if (!android.os.Process.is64Bit()) {
                dxwrapper = DXWrappers.WINED3D;
                wincomponents = Container.FALLBACK_WINCOMPONENTS;
            }
            this.graphicsDriver = GraphicsDrivers.parseIdentifiers(graphicsDriver);
            this.graphicsDriverConfig = GraphicsDrivers.parseConfigs(graphicsDriver, graphicsDriverConfig);
            this.dxwrapper = DXWrappers.parseIdentifier(dxwrapper);''',
    "Force a non-Vulkan Direct3D wrapper on ARM32, including migrated containers"
)

replace_once(
    app / "src/main/java/com/winlator/container/DXWrapperPicker.java",
    '''        for (int i = 0; i < apiNames.length; i++) {
            final TaggedSelectionBox taggedSelectionBox = new TaggedSelectionBox(context);''',
    '''        for (int i = 0; i < apiNames.length; i++) {
            // VKD3D is Vulkan-only and cannot run in this ARM32 build.
            if (i == 1 && !android.os.Process.is64Bit()) continue;
            final TaggedSelectionBox taggedSelectionBox = new TaggedSelectionBox(context);''',
    "Hide the unsupported DirectX 12/VKD3D selector on ARM32"
)

replace_once(
    app / "src/main/java/com/winlator/container/DXWrapperPicker.java",
    '''        selectedDXWrapper = DXWrappers.parseIdentifier(selectedDXWrapper);''',
    '''        selectedDXWrapper = DXWrappers.parseIdentifier(selectedDXWrapper);
        if (!android.os.Process.is64Bit()) selectedDXWrapper = DXWrappers.WINED3D;''',
    "Display WineD3D as the selected ARM32 Direct3D backend"
)

replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '        VKD3DConfigDialog.setEnvVars(dxwrapperConfig[1], envVars);',
    '        if (android.os.Process.is64Bit()) VKD3DConfigDialog.setEnvVars(dxwrapperConfig[1], envVars);',
    "Do not configure VKD3D on ARM32"
)
replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '        GeneralComponents.extractFile(GeneralComponents.Type.VKD3D, this, dxwrapperConfig[1].get("version"), DefaultVersion.VKD3D);',
    '        if (android.os.Process.is64Bit()) GeneralComponents.extractFile(GeneralComponents.Type.VKD3D, this, dxwrapperConfig[1].get("version"), DefaultVersion.VKD3D);',
    "Do not extract Vulkan-only VKD3D on ARM32"
)
replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '''    private void restoreBuiltinDllFiles(final String... dlls) {
        File rootDir = rootFS.getRootDir();
        File wineDir = new File(rootDir, rootFS.getWinePath());
        File wineSystem32Dir = new File(wineDir, "/lib/wine/x86_64-windows");
        File wineSysWoW64Dir = new File(wineDir, "/lib/wine/i386-windows");
        File containerSystem32Dir = new File(rootDir, RootFS.WINEPREFIX+"/drive_c/windows/system32");
        File containerSysWoW64Dir = new File(rootDir, RootFS.WINEPREFIX+"/drive_c/windows/syswow64");;

        for (String dll : dlls) {
            FileUtils.copy(new File(wineSysWoW64Dir, dll), new File(containerSysWoW64Dir, dll));
            FileUtils.copy(new File(wineSystem32Dir, dll), new File(containerSystem32Dir, dll));
        }
    }''',
    '''    private void restoreBuiltinDllFiles(final String... dlls) {
        // Wine32's Debian runtime supplies ELF built-in modules; Wine loads these internally.
        // Do not copy missing PE files from the upstream x86_64/i386-windows directories.
        if (!android.os.Process.is64Bit()) return;

        File rootDir = rootFS.getRootDir();
        File wineDir = new File(rootDir, rootFS.getWinePath());
        File wineSystem32Dir = new File(wineDir, "/lib/wine/x86_64-windows");
        File wineSysWoW64Dir = new File(wineDir, "/lib/wine/i386-windows");
        File containerSystem32Dir = new File(rootDir, RootFS.WINEPREFIX+"/drive_c/windows/system32");
        File containerSysWoW64Dir = new File(rootDir, RootFS.WINEPREFIX+"/drive_c/windows/syswow64");;

        for (String dll : dlls) {
            FileUtils.copy(new File(wineSysWoW64Dir, dll), new File(containerSysWoW64Dir, dll));
            FileUtils.copy(new File(wineSystem32Dir, dll), new File(containerSystem32Dir, dll));
        }
    }''',
    "Avoid copying non-existent upstream PE DLLs into a 32-bit Wine prefix"
)

replace_once(
    app / "src/main/java/com/winlator/core/ProcessHelper.java",
    '        catch (Exception e) {}',
    '''        catch (Exception e) {
            android.util.Log.e("Winlator32", "Failed to start guest command: "+command, e);
            if (terminationCallback != null) terminationCallback.call(127);
        }''',
    "Report process creation failures and complete the termination callback"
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

# ARM32 low-memory runtime tuning and automatic Red Alert DirectDraw compatibility.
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
        raise SystemExit(f"Refusing ARM32 compatibility patch ({label}): expected exactly one match, found {count}")
    path.write_text(source.replace(old, new, 1), encoding="utf-8")
    print(f"Patched: {label}")

replace_once(
    app / "src/main/java/com/winlator/xenvironment/components/GuestProgramLauncherComponent.java",
    '        envVars.put("BOX86_DYNAREC", "1");',
    '''        envVars.put("BOX86_DYNAREC", "1");
        // Prefer smaller translation blocks on low-memory ARM32 devices.
        envVars.put("BOX86_DYNAREC_BIGBLOCK", "0");
        // Box86 must be able to locate Wine and wineserver when Wine spawns child processes.
        envVars.put("BOX86_PATH", rootFS.getRootDir()+"/usr/lib/wine:"+rootFS.getRootDir()+"/usr/local/bin:"+rootFS.getRootDir()+"/usr/bin");''',
    "Conservative Box86 dynarec and child executable search path"
)

replace_once(
    app / "src/main/java/com/winlator/container/Container.java",
    '    public static final String DEFAULT_ENV_VARS = "ZINK_DESCRIPTORS=lazy ZINK_DEBUG=compact MESA_SHADER_CACHE_DISABLE=false MESA_SHADER_CACHE_MAX_SIZE=512MB mesa_glthread=true WINEESYNC=1 TU_DEBUG=noconform";',
    '    public static final String DEFAULT_ENV_VARS = "ZINK_DESCRIPTORS=lazy ZINK_DEBUG=compact MESA_SHADER_CACHE_DISABLE=false MESA_SHADER_CACHE_MAX_SIZE=128MB mesa_glthread=true WINEESYNC=1 TU_DEBUG=noconform";',
    "Reduce the default Mesa shader cache from 512 MiB to 128 MiB"
)

replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '''        String ddrawWrapper = dxwrapperConfig[0].get("ddrawWrapper", DXWrappers.WINED3D);''',
    '''        String commandLine = getWineStartCommand().toLowerCase(java.util.Locale.ENGLISH).replace('\\\\', '/');
        boolean isRedAlert = commandLine.contains("ra95.exe") ||
                commandLine.contains("ra95-spawn.exe") ||
                commandLine.contains("redalert.exe") ||
                commandLine.contains("red alert.exe") ||
                commandLine.contains("ra1.exe");
        String ddrawWrapper = dxwrapperConfig[0].get("ddrawWrapper", DXWrappers.WINED3D);
        if (!android.os.Process.is64Bit() && isRedAlert) {
            // CnC-DDraw is a better compatibility path for classic Command & Conquer DirectDraw games.
            ddrawWrapper = DXWrappers.CNC_DDRAW;
            envVars.put("MESA_EXTENSION_MAX_YEAR", "2003");
        }''',
    "Auto-select CnC-DDraw for known Red Alert executables"
)

print("Winlator32 ARM32 runtime tuning complete.")
PY

# Upgrade saved ARM32 defaults and pin Red Alert to the OpenGL renderer in CnC-DDraw.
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
        raise SystemExit(f"Refusing ARM32 compatibility patch ({label}): expected exactly one match, found {count}")
    path.write_text(source.replace(old, new, 1), encoding="utf-8")
    print(f"Patched: {label}")

replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '''            envVars.putAll(container.getEnvVars());
            if (shortcut != null) envVars.putAll(shortcut.getExtra("envVars"));''',
    '''            envVars.putAll(container.getEnvVars());
            // Migrate only the old default; preserve any explicit per-container/per-game cache choice.
            if (!android.os.Process.is64Bit() && "512MB".equals(envVars.get("MESA_SHADER_CACHE_MAX_SIZE"))) {
                envVars.put("MESA_SHADER_CACHE_MAX_SIZE", "128MB");
            }
            if (shortcut != null) envVars.putAll(shortcut.getExtra("envVars"));''',
    "Migrate existing ARM32 containers from the old 512 MiB default Mesa cache"
)

replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '''                if (!configFile.isFile()) FileUtils.copy(this, assetDir+"/ddraw.ini", configFile);''',
    '''                if (!configFile.isFile()) FileUtils.copy(this, assetDir+"/ddraw.ini", configFile);
                if (isRedAlert && configFile.isFile()) {
                    String configText = FileUtils.readString(configFile);
                    String openGLConfigText = configText.replace("renderer=auto", "renderer=opengl");
                    if (!openGLConfigText.equals(configText)) FileUtils.writeString(configFile, openGLConfigText);
                }''',
    "Force the OpenGL backend in CnC-DDraw for classic Red Alert"
)

replace_once(
    app / "src/main/java/com/winlator/XServerDisplayActivity.java",
    '''                commandLine.contains("ra95-spawn.exe") ||
                commandLine.contains("redalert.exe") ||''',
    '''                commandLine.contains("ra95-spawn.exe") ||
                commandLine.contains("ra95p.exe") ||
                commandLine.contains("redalert.exe") ||''',
    "Recognize the RA95p Red Alert executable"
)

print("Winlator32 Red Alert and saved-container tuning complete.")
PY
