# 开发环境

源码根目录是 `pubspec.yaml` 所在目录。Flutter 3.50.3 自带 Dart 3.14.3，符合仓库当前的 `sdk: ^3.11.0`。开发时以 [`pubspec.yaml`](../pubspec.yaml) 和 [`pubspec.lock`](../pubspec.lock) 的 SDK 约束为准。 [Flutter SDK 下载](https://docs.flutter.dev/install/archive)

## Windows 客户端

安装 Flutter 并将 SDK 的 `bin` 加入用户 `PATH`。Visual Studio 需要「使用 C++ 的桌面开发」工作负载，Flutter 插件需要当前会话可以创建符号链接。WebView 插件通过 `nuget.exe` 下载 Windows C++ 依赖，需要将其所在目录加入 `PATH`。调试 WebView 登录需要 WebView2 运行时。 [Flutter Windows 工具链说明](https://docs.flutter.dev/platform-integration/windows/setup) · [NuGet CLI 安装说明](https://learn.microsoft.com/en-us/nuget/install-nuget-client-tools)

```powershell
flutter doctor -v
flutter pub get
flutter devices
flutter run -d windows
```

若 Flutter 提示 `Building with plugins requires symlink support`，在当前用户会话运行 `Start-Process 'ms-settings:developers'`，开启 Windows「开发人员模式」，然后重新执行 `flutter pub get`。

执行 `flutter build windows --release` 后，x64 发布文件位于 `build/windows/x64/runner/Release/`。复制或打包整个目录，保证 exe、DLL 与 `data/` 同目录。

## Android 客户端

使用 Android SDK，JDK 17 可用于本地调试。CI 发布构建使用 JDK 21，以兼容 AGP 的 release lint。Flutter 3.50.3 对应 Android API 36 和 NDK `28.2.13676358`，本地工具链可安装 Build Tools `36.0.0`。[`android/app/build.gradle.kts`](../android/app/build.gradle.kts) 从 Flutter 读取 `compileSdkVersion` 与 `ndkVersion`。若系统同时安装了其他 JDK，可用 `flutter config --jdk-dir="<JDK 17 路径>"` 为 Flutter 选定 JDK。 [Flutter Android 工具链说明](https://docs.flutter.dev/platform-integration/android/setup)

```powershell
flutter doctor --android-licenses
flutter doctor -v
flutter devices
flutter run -d emulator-5554
flutter build apk --release
```

把示例里的 `emulator-5554` 换成 `flutter devices` 显示的设备 ID。发布 APK 位于 `build/app/outputs/flutter-apk/app-release.apk`，当前仓库使用 debug 签名配置生成 release APK。

在 Windows 上把 `PUB_CACHE` 放在源码所在的盘，再运行 `flutter pub get`，可避免 Kotlin 增量编译在插件源码与项目跨盘时出现 `different roots` 错误。例如将 `PUB_CACHE` 设置为 `D:\DevTools\Dart\PubCache`。

如果系统盘空间有限，在执行 Android 构建的 PowerShell 会话里设置 `$env:GRADLE_USER_HOME = 'D:\DevTools\Gradle\dnf-helper'`，让 Gradle 使用数据盘缓存。新开会话时需要重新设置。

## HarmonyOS NEXT

HarmonyOS 使用上游 CI 的 Flutter OHOS 3.44.9 分支和 JDK 21。构建前通过 `python scripts/prepare_ohos_build.py --apply` 切换 Flutter UI 导入及插件依赖，构建后使用 `--restore` 还原。SDK 与签名配置详见 [CI 工作流](../.github/workflows/build.yml)。

## 云端本地调试

Docker 镜像使用 Python 3.12。在 Windows 上可以从仓库根目录执行下面的命令，用 Python 虚拟环境运行 FastAPI。若本机采用 Python 3.13，可将第一条命令中的 `-3.12` 换为 `-3.13`。

```powershell
Set-Location cloud
py -3.12 -m venv .venv
& .\.venv\Scripts\python.exe -m pip install -r requirements.txt
$env:DATA_DIR = Join-Path (Get-Location) 'data\dev'
& .\.venv\Scripts\python.exe -m uvicorn app:app --host 127.0.0.1 --port 3080
```

已有安装好依赖的 `cloud/.venv` 时，在 `cloud` 目录从设置 `DATA_DIR` 的命令开始执行。

浏览器打开 [本地管理控制台](http://127.0.0.1:3080/)，从 `cloud/data/dev/config.json` 读取首次启动生成的 API Key。`GET /api/health` 可检查服务是否正常。Docker 部署使用 [`cloud/docker-compose.yml`](../cloud/docker-compose.yml)，也可参照 [README](../README.md) 中的「云端 Docker 部署」。

## 本地检查

```powershell
# 在仓库根目录
flutter analyze
flutter test

# 云端单元测试和 API 测试
Set-Location cloud
& .\.venv\Scripts\python.exe -m unittest -v test_engine
```

Flutter 测试使用模拟请求，云端 API 测试使用临时数据目录。CI 的 Flutter 校验、APK 和 Windows 压缩包流程见 [`.github/workflows/build.yml`](../.github/workflows/build.yml)。
