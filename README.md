<p align="center">
  <img src="app/assets/branding/app_icon_master.png" width="128" alt="馋 · CraveMap 应用图标">
</p>

<h1 align="center">CraveMap · 馋</h1>

<p align="center"><strong>馋有回甘　席有余人</strong><br>只记自己吃过的店，和当时那口馋。</p>

CraveMap（馋）是一款**本地优先的 Android 个人美食地图**，用 Flutter 写成。打开就是自己的真实地图：吃过的店按远近列在下面，点开能看吃了什么、还馋不馋，以及那顿饭的记忆。它不做点评、不排榜，也不替人判店，只把「哪一口还对味」留给自己。

> 当前版本 **v0.5.0**，仍在 0.x 阶段：可以在 [GitHub Releases](https://github.com/Asao8848/CraveMap/releases) 直接下载正式签名的 arm64 安装包（自 v0.4.0 起提供），也可以自己构建调试包，或按说明配置自己的正式 keystore 构建 release 包；APK 不进源码树，也未上架。

## 现在能做什么

- **地图首屏**：高德真实底图与定位；已定位的店按由近到远排列，点地图店名或列表条目都能开点卡。首次使用前单独征求高德地图隐私同意，不同意也能只用列表记账。
- **记一家店，也记一桌菜**：店名必填，可记分类、整体馋度、想吃与吃过的菜、每道菜自己的评价、备注和饭局记忆；可搜地点或上地图选点，也可以只记吃过的店、不挂坐标。
- **我的馋单**：按店名、菜名、记忆搜索，并可和馋度、预设分类叠加筛选。馋度只由自己定。
- **同席的人**：录入时可选记下「那天和谁」，姓名只存在本机；店卡上以小标签显示，馋单里能按人名筛出和他吃过的店与顿数（按店计）。姓名可与关键词、馋度、分类叠加筛选，不填不影响原有记录。
- **照片**：每道菜可选一张照片，整顿饭另有一张选填的同席照；存在应用私有目录，换图、删除或删店时一并清理。
- **自己的高德 Key**：第一次打开时在引导页填写自己的 Android Key，之后可在设置页重新填写更换；Key 只保存在这台手机里，源码、构建参数和日志都不带 Key。
- **备份与换机**：设置页的「导出备份」把店铺、菜品、照片与数据库（v3 起含同席人）打成 zip，经系统保存面板由自己选存哪；「从备份包导入」先在临时目录校验包的完整性和路径安全，再预览将导入的店／菜／照片数，确认后才替换现有记录。取消或失败不动原数据，导入前的旧库在本机留一份 `.bak`。旧格式备份仍可导入，同席人随 v3 备份往返保留。备份全程不联网，不经分享面板外发。
- **席帖**：店卡操作行的「留一帖」把一顿饭做成一张 1080×1440 的竖版卡：有可读的同席照用同席照，否则用第一张可读的菜品照，都没有就走纸纹竖排。卡面只有店名、日期、那天的菜、馋度印、笔记里的一句引文和页脚「馋 CraveMap／席有余人」，不印地址、人均、评分、排行或同席人姓名。预览页可以「存图」到系统图库，也可以把这一张 PNG「分享」给别的应用；进预览不会自动存、不会自动发，也不主动要权限。
- **正式签名**：release 构建必须由仓库外的正式 keystore 提供本机签名配置，缺失就明确报错并中止，不会退回 debug 签名；步骤见[正式签名发布说明](app/android/签名发布说明.md)。

## 自己的 Key，自己的数据

- **Key 怎么存**：仅保存在应用私有 `SharedPreferences`，是明文而不是系统级密钥库；应用只检查非空与 32 位十六进制形状，能否出图、定位仍由高德联网校验决定。卸载或清除应用数据后要重填；设置页可以重新填写更换，格式不对时旧 Key 保持不变，保存成功后地图会用新 Key，不碰店铺记录、照片、备份或隐私同意。
- **数据在哪**：店铺、菜品、评价、同席人姓名、照片都留在本机；项目没有服务器、账号或遥测。**底图、定位与选点需要联网并由高德 SDK 处理**，其余记账可离线使用。
- **备份边界**：备份包包含数据库与照片，不含高德 Key、隐私同意等本机偏好，请自行妥善保管；应用不上传、不云同步，也没有跨机自动同步。卸载／清除应用数据仍会清掉本机记录，换机或清数据前请先自行导出备份。
- **席帖边界**：生成卡面只读取本机店铺记录、照片与随包字体，不改数据库、原图、偏好或高德 Key。存图与分享只在你看过预览并点了按钮之后发生：存图交给系统媒体库，分享只把生成的那一张 PNG 交给系统分享面板，应用不自己上传，目标应用怎么处理由你与它决定。Android 10 及以上可直接存图，更低版本或系统不支持时会明确提示。
- **当前边界**：源码树里只有运行源码与构建说明，**不存放 APK、Key、真实位置或任何人的用餐数据**；正式签名安装包只作为 GitHub Releases 的附件提供（自 v0.4.0 起），未做应用商店上架。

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

自行构建正式签名包需先按[正式签名发布说明](app/android/签名发布说明.md)准备仓库外的 keystore 与本机 `app/android/key.properties`（不入库），再执行 `flutter build apk --release --split-per-abi --target-platform android-arm64 --no-pub`。

## 仓库结构

| 路径 | 内容 |
|---|---|
| `app/lib/` | Flutter 源码：启动与首装引导、录入与馋单、设置与备份导入导出、SQLite 存储、自定地图接口及高德实现、席帖渲染与预览 |
| `app/test/` | 264 条离线自动化测试（仓储与 v3 迁移、同席人与筛选、照片、地图坐标／授权、首次引导、备份校验与恢复、更换 Key、正式签名配置守卫、席帖版式与渲染／PNG 校验／存图分享编排） |
| `app/android/` | Android 工程与图标、启动资源；[签名发布说明](app/android/签名发布说明.md)说明如何用仓库外 keystore 构建 release 包 |
| `app/assets/` | 应用图标母稿与霞鹜文楷、Noto Serif SC 字体（均随附 OFL 许可） |
| `app/third_party/amap_map2/` | 锁定的上游插件 `amap_map2 1.0.5`，只做 Gradle／SDK 兼容适配，见 [PATCHES.md](app/third_party/amap_map2/PATCHES.md)；保留上游许可 |
| `CHANGELOG.md` | 版本更新与验证边界 |

## 许可

本项目以 [MIT License](LICENSE) 发布。`app/third_party/amap_map2/` 与随附字体保留各自上游许可，使用前请一并阅读。
