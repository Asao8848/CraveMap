<p align="center">
  <img src="app/assets/branding/app_icon_master.png" width="128" alt="馋 · CraveMap 应用图标">
</p>

<h1 align="center">CraveMap · 馋</h1>

<p align="center"><strong>馋有回甘　席有与人</strong><br>只记自己吃过的店，和当时那口馋。</p>

CraveMap（馋）是一款**本地优先的 Android 个人美食地图**，用 Flutter 写成。打开就是自己的真实地图：吃过的店按远近列在下面，点开能看吃了什么、还馋不馋，以及那顿饭的记忆。它不做点评、不排榜，也不替人判店，只把「哪一口还对味」留给自己。

> 当前版本 **v0.2.0**，仍在 0.x 阶段：可以自己构建调试包，正式发布签名、备份和上架还没做。

## 现在能做什么

- **地图首屏**：高德真实底图与定位；已定位的店按由近到远排列，点地图店名或列表条目都能开点卡。首次使用前单独征求高德地图隐私同意，不同意也能只用列表记账。
- **记一家店，也记一桌菜**：店名必填，可记分类、整体馋度、想吃与吃过的菜、每道菜自己的评价、备注和饭局记忆；可搜地点或上地图选点，也可以只记吃过的店、不挂坐标。
- **我的馋单**：按店名、菜名、记忆搜索，并可和馋度、预设分类叠加筛选。馋度只由自己定。
- **照片**：每道菜可选一张照片，整顿饭另有一张选填的同席照；存在应用私有目录，换图、删除或删店时一并清理。
- **自己的高德 Key**：第一次打开时在引导页填写自己的 Android Key，它只保存在这台手机里；源码、构建参数和日志都不带 Key。

## 自己的 Key，自己的数据

- **Key 怎么存**：仅保存在应用私有 `SharedPreferences`，是明文而不是系统级密钥库；应用只检查非空与 32 位十六进制形状，能否出图、定位仍由高德联网校验决定。卸载或清除应用数据后要重填，当前没有应用内换 Key 入口。
- **数据在哪**：店铺、菜品、评价、照片都留在本机；项目没有服务器、账号或遥测。**底图、定位与选点需要联网并由高德 SDK 处理**，其余记账可离线使用。
- **当前边界**：还没有备份、恢复、导入导出或跨机同步，卸载／清除应用数据会丢掉记录。这里只有运行源码和调试构建流程，**不发布 APK、Key、真实位置或任何人的用餐数据**。

## 从源码构建

需要 Flutter 与 Android 工具链。当前工程以 **Flutter 3.50.3 stable／Dart 3.14.3** 验证，`compileSdk 37`、`targetSdk 36`、`minSdk 24`，JDK 与 Android SDK 需满足 Flutter 和 Gradle 的要求。

```bash
git clone https://github.com/Asao8848/CraveMap.git
cd CraveMap/app
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --split-per-abi --target-platform android-arm64 --no-pub
```

arm64 调试包输出到 `app/build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk`。x86_64 模拟器请用 `--target-platform android-x64` 另出包，不要把 arm64 包装到 x86_64 模拟器上。更多说明见 [Flutter 工程说明](app/README.md)。

## 仓库结构

| 路径 | 内容 |
|---|---|
| `app/lib/` | Flutter 源码：启动与首装引导、录入与馋单、SQLite 存储、自定地图接口及高德实现 |
| `app/test/` | 70 条离线自动化测试（仓储、筛选、照片、地图坐标／授权、首次引导） |
| `app/android/` | Android 工程与图标、启动资源 |
| `app/assets/` | 应用图标母稿与霞鹜文楷字体（随附 OFL 许可） |
| `app/third_party/amap_map2/` | 锁定的上游插件 `amap_map2 1.0.5`，只做 Gradle／SDK 兼容适配，见 [PATCHES.md](app/third_party/amap_map2/PATCHES.md)；保留上游许可 |
| `CHANGELOG.md` | 版本更新与验证边界 |

## 许可

本项目以 [MIT License](LICENSE) 发布。`app/third_party/amap_map2/` 与随附字体保留各自上游许可，使用前请一并阅读。
