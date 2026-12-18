# 馋 · Flutter 工程

CraveMap 的 Android 工程（Dart 包名 `food_map`，应用 ID `com.linwan.food_map`）。项目介绍与构建总览见[根 README](../README.md)。

## 源码地图

| 路径 | 职责 |
|---|---|
| `lib/main.dart` · `lib/onboarding_gate.dart` · `lib/app.dart` | 启动分流：读本机 Key，决定去首次引导还是主界面；再注入数据库、照片目录与地图 provider |
| `lib/core/amap_key_store.dart` | 高德 Android Key 的本机存取（应用私有 SharedPreferences）与形状检查 |
| `lib/core/theme.dart` | 暖纸色主题、霞鹜文楷与表单样式 |
| `lib/data/` | 店铺／菜品模型、SQLite schema、仓库、照片落盘；不依赖 UI，也不依赖地图 SDK |
| `lib/widgets/` | 店铺卡、评价标记、底部导航等 |
| `lib/screens/` | 首次引导、地图首屏、录入／编辑表单、全部馋单等 |
| `lib/map/` | 自定义地图接口与 `amap_map2` 实现（隐私同意、定位、Marker、回传店 id） |
| `third_party/amap_map2/` | 锁定的 `amap_map2 1.0.5` 插件；仅做 Gradle 适配，见 [PATCHES.md](third_party/amap_map2/PATCHES.md) |
| `assets/fonts/` · `assets/branding/` | LXGW WenKai Regular 与 OFL 许可；应用图标母稿 |
| `test/` | 仓储、页面、地图坐标／授权、照片与首次引导等 70 条离线自动化测试 |

## 首次启动与自己的高德 Key

- **首装必填**：打开先是暖色引导，露出应用图标、应用名「馋」与完整 slogan「馋有回甘　席有余人」。高德 Android Key 在这一页填，不能跳过；存进本机后才进主界面。
- **Key 从哪里来**：到高德开放平台注册并完成个人开发者认证，创建应用后添加 Key，服务平台选「Android 平台」，绑定包名 `com.linwan.food_map` 和打包用的签名证书 SHA1。自己打的 debug 包填 debug 签名的 SHA1；Web 服务 Key 在地图上用不了。应用内也有折叠的申请步骤。
- **校验到哪一步**：应用只查 Key 非空、去掉首尾空白后是 32 位十六进制字符；它是否真能出图、定位，要等高德 SDK 实际联网调用才知道。Key 可点眼睛图标核对，填错会在输入框下方直接提示。
- **只留本机**：Key 存在应用私有 SharedPreferences（明文，不是系统级密钥库；它受包名与签名绑定，不是高德账号密码）。应用代码不把它写进日志、源码或构建参数；卸载或清除应用数据后需重填。当前只在首装填一次，没有应用内更换 Key 的入口；形状合法但实际不可用时，也需清应用数据回到引导。首次使用地图前的高德隐私同意仍单独征求，可以选「先不用地图」只用列表记账。
- **不进构建**：v0.2.0 起不从 `--dart-define` 或外部配置文件读 Key，出包不需要任何密钥文件；仓库不存 Key、APK 或真实位置数据。

## 本地运行

需要 Flutter（本工程以 3.50.3 stable／Dart 3.14.3 验证）、Android SDK（`compileSdk 37`／`targetSdk 36`／`minSdk 24`）与满足 Gradle 要求的 JDK。先让 `flutter`、`java` 和 Android SDK 环境变量可用，再在 `app/` 目录执行：

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --split-per-abi --target-platform android-arm64 --no-pub
```

arm64 调试包位于 `build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk`。这只是调试构建，不是发布签名包。

- **非 ASCII 工程路径**：若仓库放在中文等非 ASCII 目录，`android/gradle.properties` 已设 `android.overridePathCheck=true` 显式放行；当前工程没有自编 NDK/CMake 原生库，以后若引入，需单独验证路径兼容。
- **按 ABI 出包**：x86_64 模拟器请用 `--target-platform android-x64` 单独构建；不要把 arm64 包装进 x86_64 模拟器，再拿缺少 `libflutter.so` 当作业务错误。
- **平台状态**：Android 是当前唯一维护和验证过的目标；iOS 与其他平台未完成，也未配置正式发布签名。
