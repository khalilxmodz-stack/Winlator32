# ARM32 overlay layout

The upstream Android source is the nested `app` project inside the root `app` Git submodule:

- Submodule root: `app/`
- Gradle root / wrapper: `app/gradlew`
- Android application module: `app/app/`
- Application Gradle file: `app/app/build.gradle`
- JNI CMake entry point: `app/app/src/main/cpp/CMakeLists.txt`

`tools/prepare-app-arm32.sh` applies the port overlay to that module during CI without changing the recorded upstream submodule commit.
