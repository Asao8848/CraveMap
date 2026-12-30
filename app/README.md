# 馋 · Flutter 工程

CraveMap 的 Android 工程（Dart 包名 `food_map`，应用 ID `com.linwan.food_map`）。项目介绍与构建总览见[根 README](../README.md)。

## 源码地图

| 路径 | 职责 |
|---|---|
| `lib/main.dart` · `lib/onboarding_gate.dart` · `lib/app.dart` | 启动分流：读本机 Key，决定去首次引导还是主界面；再注入数据库、照片目录与地图 provider |
| `lib/core/amap_key_store.dart` | 高德 Android Key 的本机存取（应用私有 SharedPreferences）与形状检查 |
| `lib/core/theme.dart` | 暖纸色主题、界面字体与表单样式 |
| `lib/data/` | 店铺／菜品／同席人模型、SQLite schema（v3）、仓库、照片落盘、备份包读写与替换（`backup_service.dart`）、本地库（`local_shop_store.dart`）；不依赖 UI，也不依赖地图 SDK |
| `lib/widgets/` | 店铺卡、评价标记、底部导航等 |
| `lib/screens/` | 首次引导、地图首屏、录入／编辑表单、全部馋单、设置页（`settings_page.dart`：导出／导入备份、更换 Key）、席帖预览页（`xatie_preview_page.dart`：存图／分享）、回味页（`recall_page.dart`：一次翻一家旧店）、十印成册解锁弹窗（`recall_unlock_dialog.dart`）等 |
| `lib/core/recall_unlock_store.dart` | 「回味」解锁标记的本机偏好读写（`recall_unlocked_v1`） |
| `lib/core/recall_motion.dart` · `lib/core/recall_palette.dart` | 回味页与解锁弹窗的动效时长、曲线与暖墨色板 |
| `lib/xatie/` | 「席帖」卡面：颜色与版式真值（`xatie_tokens.dart`）、文案投影与文本收敛、字体加载、照片与纸纹、PNG 结构校验（`xatie_png.dart`／`xatie_zlib.dart`）、存图与分享编排（`xatie_service.dart`／`xatie_gallery.dart`） |
| `lib/map/` | 自定义地图接口与 `amap_map2` 实现（隐私同意、定位、Marker、回传店 id） |
| `third_party/amap_map2/` | 锁定的 `amap_map2 1.0.5` 插件；仅做 Gradle 适配，见 [PATCHES.md](third_party/amap_map2/PATCHES.md) |
| `assets/fonts/` · `assets/branding/` | LXGW WenKai Regular 与 Noto Serif SC（`NotoSerifSC-VF.ttf`，均随附 OFL 许可文本）；应用图标母稿 |
| `test/` | 仓储与 v3 迁移、同席人与筛选、页面、地图坐标／授权、照片、首次引导、备份校验与恢复、更换 Key、正式签名配置守卫、席帖版式与渲染／PNG 校验／存图分享编排、回味解锁与翻页／只读边界／入场与弹窗表现层等 332 条离线自动化测试 |

## 自己的高德 Key：首装与更换

- **首装必填**：打开先是暖色引导，露出应用图标、应用名「馋」与完整 slogan「馋有回甘　席有余人」。高德 Android Key 在这一页填，不能跳过；存进本机后才进主界面。
- **Key 从哪里来**：到高德开放平台注册并完成个人开发者认证，创建应用后添加 Key，服务平台选「Android 平台」，绑定包名 `com.linwan.food_map` 和打包用的签名证书 SHA1。自己打的 debug 包填 debug 签名的 SHA1；Web 服务 Key 在地图上用不了。应用内也有折叠的申请步骤。
- **校验到哪一步**：应用只查 Key 非空、去掉首尾空白后是 32 位十六进制字符；它是否真能出图、定位，要等高德 SDK 实际联网调用才知道。Key 可点眼睛图标核对，填错会在输入框下方直接提示。
- **只留本机**：Key 存在应用私有 SharedPreferences（明文，不是系统级密钥库；它受包名与签名绑定，不是高德账号密码）。应用代码不把它写进日志、源码或构建参数；卸载或清除应用数据后需重填。首次使用地图前的高德隐私同意仍单独征求，可以选「先不用地图」只用列表记账。
- **设置页更换**：设置页的「高德地图 Key」可以重新填写。校验与首装一致：去掉首尾空白后须为 32 位十六进制字符；空、过短、过长、非十六进制或中间带空白都会被拒绝，旧 Key 保持不变。保存成功后重建地图并提示「换好了，地图会用新的 Key。」，不回引导，也不碰店铺、菜品、照片、数据库、备份或其它偏好。
- **不进构建**：v0.2.0 起不从 `--dart-define` 或外部配置文件读 Key，出包不需要任何密钥文件；仓库源码树不存 Key、APK 或真实位置数据，正式签名安装包只挂在 GitHub Releases。

## 同席的人

- **录入**：店铺表单里的「同席的人（选填）」可输入姓名点「加上」或回车，生成可单独移除的姓名标签；也可一次输入多个，用 `、`、`,` 或 `，` 分隔。保存时输入框里尚未点加的姓名一并存入；去首尾空白、去重、保留顺序。
- **存储**：schema v3 新增 `shop_companions` 表（`shop_id` 外键关联 `shops(id)`，`ON DELETE CASCADE`）与 `idx_shop_companions_shop_id` 索引。旧库打开时自动迁移，原有数据保留；新增或编辑店铺时在同一事务里先删后插，删店级联清理。
- **展示与筛选**：有同席人的店卡以小标签显示人名。馋单筛选面板列出全部同席人（去重、字典序），点选后按姓名精确筛选，可与关键词、馋度、分类叠加，显示「和 X 吃过 N 顿」（按店计）与结果数；关键词不搜同席人。姓名只在本机，不做社交或公开分享。

## 备份与换机

- **导出**：设置页「导出备份」把数据库与照片目录打成 zip（含 `food_map.db` 与 `photos/`；v3 起数据库内含同席人表），经系统保存面板由用户选择存到哪里，应用没有独立分享入口。取消保存会提示「没保存，备份没导出。」且不留导出文件。备份不含高德 Key、隐私同意或其它偏好，全程不联网。
- **导入**：设置页「从备份包导入」经系统文件选择器选中备份后，先在临时目录校验 zip 完整性与 CRC、数据库结构与完整性、外键和照片引用、路径是否越界等；通过后预览将导入的店／菜／照片数，用户确认「覆盖并导入」才替换当前记录。取消、校验失败或未确认都不动现有数据；替换前会把本机旧库留一份 `.bak`（再次导入时更新为那次替换前的旧库）。畸形、损坏或越界的包会给出明确提示。
- **兼容**：Android 运行时由 sqflite 自动建的 `android_metadata` 表在导入校验中被精确容忍（结构、主键与行数都受限），其余未知、重复或畸形对象仍拒绝；旧包可导入。v3 备份额外校验收录的同席人表与索引，放行不同店的同名，拒收缺表／缺索引／缺列／类型错误／外键不对／孤儿行，以及只含空白、首尾带空白或同店重名的姓名；畸形 v3 备份整包拒收，现役数据与旧 `.bak` 不动。

## 席帖（留一帖）

- **入口**：店卡操作行的「留一帖」在「我的馋单」列表与地图点卡两处都通到同一个预览页；旧有操作不变。
- **选图**：有可读的同席照用同席照（C），否则用录入顺序里第一张可读的菜品照（A），都没有就是纸纹竖排（B）。坏图、缺文件、0 字节、目录或非法路径都按没有照片处理，全部不可读时落 B，不崩不白屏。
- **卡面**：1080×1440 竖版，颜色与版式以 `lib/xatie/xatie_tokens.dart` 为准。店名大字、日期 `YYYY.MM.DD`、按录入顺序的菜名、馋度印（还馋／解馋／对味／没对上口；没填或未知不盖印）、笔记第一句作引文、固定页脚「馋 CraveMap／席有余人」。没有笔记或没有菜名时对应区域整块不显；店名、菜名、引文过长时在界内收字号或省略，省略号计入实测宽度；emoji、ZWJ 组合、国旗、肤色、生僻字与超长英文串都不越界。卡面不印地址、人均、评分、排行，也不印同席人姓名。
- **字体**：标题用随包的 Noto Serif SC（`assets/fonts/NotoSerifSC-VF.ttf`，`OFL-NotoSerifSC.txt` 随附并打进 APK），引文沿用霞鹜文楷；不打包专有字体。
- **存图与分享**：进预览只准备卡面，不自动存、不自动发、不主动要权限。点「存图」在 Android 10 及以上经系统 MediaStore 写入图库，不申请宽泛存储权限；更低版本或系统不支持时给出中文提示，不假装成功。点「分享」只把生成的这一张 PNG 交给系统分享面板；取消不算失败，失败有中文提示可重试。临时文件只在应用缓存子目录，结束即清理。
- **成品校验**：交给系统前，PNG 必须通过结构与解码校验——签名、逐块 CRC-32、IHDR 为 1080×1440 的 8 位 RGB 或 RGBA、IDAT 连续且解压长度精确、滤镜字节合法、RGBA 展开后 alpha 全为 255、IEND 后没有多余字节，zlib 流还必须恰好消费完。不合格的图在落盘前就被拒收并给出失败提示；同一目录的存图／分享串行执行，不互相踩临时文件。
- **只读**：席帖只读本机数据库与 `photos/` 目录，不写库、不改 v3 schema 与迁移、不动原图、不碰偏好或高德 Key；没有新增第三方 pub 依赖。
- **原生桥**：Android 侧 `XatieBridge.kt` 经 `MethodChannel('food_map/xatie')` 提供 `saveImage` / `shareImage`，FileProvider 只暴露生成的临时文件，不对外暴露原始照片目录。

## 回味

- **解锁门槛**：按全部店数算满 10 家，不按筛选后的店数或记录条数。默认关闭，标记写在应用私有 `SharedPreferences`（key `recall_unlocked_v1`）。列表加载或导入后看到完整库满 10 家，静默置位；手动新建跨过第 10 家时，先置位并刷新列表，再弹一次「回味，开了」。写入失败不弹、不置真、不崩，留待下次常规加载重试。解锁后不回退：删到 10 家以下甚至删空，入口仍在，也不再弹窗。
- **入口**：解锁后「全部」页页头齿轮左侧出现「回味」；未解锁时不渲染。不占底栏，不上地图首屏。
- **回味页**：一次翻一家旧店，只读库里的真实记录——同席照、店名、日期 `YYYY.MM.DD`、馋度、笔记全文、同席人、菜品原序及每张菜照与自己的馋度和笔记；较长内容可以滚。随机只从当前库抽，换一家剔除刚看过的那家；单店不会翻丢，两店交替，删店不残留；空池给空态，读取失败可重试。
- **表现层（v0.7.0）**：回味页改用旧饭笺纸页，每次进入从入口小签处晕开暖墨（约 520ms），「再翻一个」取实底主按钮样式、「留一帖」取描边次按钮样式，馋度用朱砂／橄榄小印，无可读照片时走题签。十家解锁弹窗保留眉题「十家，攒满了」，十印成册约 1 秒，按钮约 1 秒后就绪，整个生命周期只播一次。系统开启「减弱动态」时直达终态；不加音效、彩带、金币或倒计时。
- **照片与同席**：坏图、缺文件、越界路径一律按无图；同席人只在回味页只读显示，去重保序，不印在席帖、不进弹窗与日志。
- **留一帖**：进入既有席帖预览当前这一家，不自动存、不自动发；席帖渲染与存图分享链路不变。
- **边界**：不升库（schema 仍 v3）、不改备份格式、解锁标记不进导出包、不新增 pub 依赖、不改原生层与平台通道、不联网。

## 本地运行

需要 Flutter（本工程以 3.50.3 stable／Dart 3.14.3 验证）、Android SDK（`compileSdk 37`／`targetSdk 36`／`minSdk 24`）与满足 Gradle 要求的 JDK。先让 `flutter`、`java` 和 Android SDK 环境变量可用，再在 `app/` 目录执行：

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --split-per-abi --target-platform android-arm64 --no-pub
```

arm64 调试包位于 `build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk`。这只是调试构建，不是发布签名包。

构建正式签名的 arm64-v8a release 包需先按[签名发布说明](android/签名发布说明.md)在仓库外准备 keystore，并配置本机 `android/key.properties`（已被忽略、不入库），再执行 `flutter build apk --release --split-per-abi --target-platform android-arm64 --no-pub`。缺配置时 release 构建明确报错并中止，不会回退 debug 签名；debug 构建不受影响。产物位于 `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`。自 v0.4.0 起，官方构建的正式签名 arm64 安装包作为 GitHub Releases 附件发布，不必自己出包。

- **非 ASCII 工程路径**：若仓库放在中文等非 ASCII 目录，`android/gradle.properties` 已设 `android.overridePathCheck=true` 显式放行；当前工程没有自编 NDK/CMake 原生库，以后若引入，需单独验证路径兼容。
- **按 ABI 出包**：x86_64 模拟器请用 `--target-platform android-x64` 单独构建；不要把 arm64 包装进 x86_64 模拟器，再拿缺少 `libflutter.so` 当作业务错误。
- **平台状态**：Android 是当前唯一维护和验证过的目标；iOS 与其他平台未完成。
