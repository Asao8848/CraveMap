# 本地补丁 · amap_map2 1.0.5

上游包：`amap_map2 1.0.5`（未改动 Dart / 原生源码）。

## 2026-12-17 · Android compileSdk 36

- 原状：`android/build.gradle` 固定 `compileSdk 35`。
- 原因：Flutter 3.50.3 传递依赖的 `flutter_plugin_android_lifecycle` AAR 元数据要求依赖方 compileSdk ≥ 36，原包在 `:amap_map2:checkDebugAarMetadata` 失败。
- 改动：仅把 `android/build.gradle` 的 `compileSdk 35` 改为 `compileSdk 36`。
- 升级插件时先检查上游是否已修复；已修复就删除 `third_party/amap_map2` 和根 `pubspec.yaml` 的 `dependency_overrides`，恢复 pub.dev 原包。

## 2026-12-17 · 定位/地图合并 SDK 升到官方稳定版

- 原依赖：`com.amap.api:3dmap-location-search:11.2.000_loc11.2.000_sea9.8.0`。
- 改动：`android/build.gradle` 改为 Maven Central 当前稳定版 `11.3.100_loc11.3.101_sea9.8.1`。
- 原因：模拟器上定位报错后，用来排除旧版 SDK 因素。升级后编译成功，真机上底图与定位正常。改动只涉及 Gradle 依赖坐标，未改插件 Dart/Java 源码。
- 以后升级插件时先核对上游锁定的 SDK 版本；此版本已在本项目 Android arm64 调试包真机验证过底图、定位、权限流程。
