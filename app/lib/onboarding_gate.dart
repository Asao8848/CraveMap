import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/amap_key_store.dart';
import 'core/location_cache.dart';
import 'core/map_consent_store.dart';
import 'core/recall_unlock_store.dart';
import 'core/theme.dart';
import 'data/backup_file_gateway.dart';
import 'data/backup_service.dart';
import 'data/dish_photo_store.dart';
import 'data/shop_repository.dart';
import 'map/map_provider.dart';
import 'screens/onboarding_page.dart';

typedef AmapProviderBuilder = MapProvider Function(String key);

/// 启动分流：本机没有可用的高德 Key 就进首次引导；存过才进主界面。
///
/// 地图 SDK 不在这里初始化。用户进了主界面，还要先单独同意高德隐私说明。
class AmapOnboardingGate extends StatefulWidget {
  const AmapOnboardingGate({
    super.key,
    required this.store,
    required this.keyStore,
    required this.createMapProvider,
    this.consentStore,
    this.locationCache,
    this.photoStore,
    this.backupService,
    this.fileGateway,
    this.recallUnlockStore,
  });

  final ShopStore store;
  final AmapKeyStore keyStore;
  final AmapProviderBuilder createMapProvider;
  final MapConsentStore? consentStore;
  final LocationCache? locationCache;
  final DishPhotoStore? photoStore;
  final BackupService? backupService;
  final BackupFileGateway? fileGateway;
  final RecallUnlockStore? recallUnlockStore;

  @override
  State<AmapOnboardingGate> createState() => _AmapOnboardingGateState();
}

class _AmapOnboardingGateState extends State<AmapOnboardingGate> {
  bool _loading = true;
  MapProvider? _provider;

  @override
  void initState() {
    super.initState();
    _loadSavedKey();
  }

  Future<void> _loadSavedKey() async {
    String? saved;
    try {
      saved = await widget.keyStore.readKey();
    } catch (_) {
      // 读不出来就当作还没配，不能让一个坏记录把 app 挡在启动页。
      saved = null;
    }
    if (!mounted) return;
    final provider = saved != null && looksLikeAmapAndroidKey(saved)
        ? widget.createMapProvider(normalizeAmapKey(saved))
        : null;
    setState(() {
      _provider = provider;
      _loading = false;
    });
  }

  Future<void> _saveKeyAndEnter(String key) async {
    final normalized = normalizeAmapKey(key);
    await widget.keyStore.saveKey(normalized);
    final provider = widget.createMapProvider(normalized);
    if (!mounted) return;
    setState(() => _provider = provider);
  }

  /// 应用内换 Key：先落盘，存成功了才换掉内存里的 provider。
  /// 保存抛错时旧 Key 和旧 provider 都原样留着；同值也走一遍保存并重建。
  Future<void> _changeKey(String key) async {
    final normalized = normalizeAmapKey(key);
    final provider = widget.createMapProvider(normalized);
    await widget.keyStore.saveKey(normalized);
    if (!mounted) return;
    setState(() => _provider = provider);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return MaterialApp(
        title: '馋',
        debugShowCheckedModeBanner: false,
        theme: buildWarmTheme(),
        home: const Scaffold(
          backgroundColor: AppColors.background,
          body: Center(
            child: SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: AppColors.primary,
              ),
            ),
          ),
        ),
      );
    }
    final provider = _provider;
    if (provider == null) {
      return MaterialApp(
        title: '馋',
        debugShowCheckedModeBanner: false,
        theme: buildWarmTheme(),
        home: OnboardingPage(onSubmit: _saveKeyAndEnter),
      );
    }
    return FoodMapApp(
      store: widget.store,
      mapProvider: provider,
      consentStore: widget.consentStore,
      locationCache: widget.locationCache,
      photoStore: widget.photoStore,
      backupService: widget.backupService,
      fileGateway: widget.fileGateway,
      onChangeKey: _changeKey,
      recallUnlockStore: widget.recallUnlockStore,
    );
  }
}
