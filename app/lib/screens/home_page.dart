import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/location_cache.dart';
import '../core/map_consent_store.dart';
import '../core/recall_motion.dart';
import '../core/recall_unlock_store.dart';
import '../core/theme.dart';
import '../data/backup_file_gateway.dart';
import '../data/backup_service.dart';
import '../data/dish_photo_store.dart';
import '../data/models.dart';
import '../data/shop_repository.dart';
import '../map/map_provider.dart';
import 'map_page.dart';
import 'recall_page.dart';
import 'recall_unlock_dialog.dart';
import 'settings_page.dart';
import 'shop_form_page.dart';
import 'shop_list_page.dart';

enum _HomeTab { map, all }

/// 应用骨架：默认落在「地图」首屏，底部中间是记一笔的加号，「全部」负责检索筛选。
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.store,
    required this.consentStore,
    this.mapProvider,
    this.locationCache,
    this.photoStore,
    this.backupService,
    this.fileGateway,
    this.onChangeKey,
    this.recallUnlockStore,
    this.motion,
  });

  final ShopStore store;
  final MapProvider? mapProvider;
  final LocationCache? locationCache;
  final MapConsentStore consentStore;
  final DishPhotoStore? photoStore;
  final BackupService? backupService;
  final BackupFileGateway? fileGateway;
  final Future<void> Function(String key)? onChangeKey;
  final RecallUnlockStore? recallUnlockStore;
  final RecallMotion? motion;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  _HomeTab _tab = _HomeTab.map;
  bool _consentLoaded = false;
  bool? _mapConsent;
  bool _askedThisLaunch = false;
  int _dataVersion = 0;
  late final RecallUnlockStore _unlockStore;
  late final Future<void> _initialUnlockLoad;
  bool _unlocked = false;
  bool _unlockPrompted = false;
  Future<bool>? _unlockWriteFuture;
  Completer<int?>? _manualRefreshCompleter;
  bool _recallOpening = false;
  Offset? _lastRecallOrigin;

  @override
  void initState() {
    super.initState();
    _unlockStore = widget.recallUnlockStore ?? MemoryRecallUnlockStore();
    _initialUnlockLoad = _loadInitialUnlock();
    if (widget.mapProvider != null) {
      _loadConsent();
    }
  }

  Future<void> _loadInitialUnlock() async {
    bool saved;
    try {
      saved = await _unlockStore.readUnlocked();
    } catch (_) {
      saved = false;
    }
    if (!saved || !mounted) return;
    setState(() => _unlocked = true);
  }

  /// 唯一的写入口。同一时刻只发一次写请求，失败不置真，下一次列表加载可重试。
  Future<bool> _writeUnlockedOnce() {
    if (_unlocked) return Future<bool>.value(true);
    final pending = _unlockWriteFuture;
    if (pending != null) return pending;
    final future = _writeUnlockedWorker();
    _unlockWriteFuture = future;
    future.whenComplete(() {
      if (identical(_unlockWriteFuture, future)) _unlockWriteFuture = null;
    });
    return future;
  }

  Future<bool> _writeUnlockedWorker() async {
    bool written;
    try {
      written = await _unlockStore.writeUnlocked(true);
    } catch (_) {
      written = false;
    }
    if (!written) return false;
    if (mounted) {
      setState(() => _unlocked = true);
    } else {
      _unlocked = true;
    }
    return true;
  }

  void _onShopsLoaded(int? count) {
    final manual = _manualRefreshCompleter;
    if (manual != null && !manual.isCompleted) {
      _manualRefreshCompleter = null;
      manual.complete(count);
      return;
    }
    unawaited(_unlockSilentlyIfNeeded(count));
  }

  Future<void> _unlockSilentlyIfNeeded(int? count) async {
    await _initialUnlockLoad;
    if (!mounted || _unlocked || count == null || count < 10) return;
    await _writeUnlockedOnce();
  }

  Future<void> _loadConsent() async {
    final saved = await widget.consentStore.readMapConsent();
    if (!mounted) return;
    setState(() {
      _mapConsent = saved;
      _consentLoaded = true;
    });
    if (saved == null && !_askedThisLaunch) {
      _askedThisLaunch = true;
      await _askConsent();
    }
  }

  Future<void> _askConsent() async {
    final agreed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: AppColors.card,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: Text(
            '地图要先说清一件事',
            style: Theme.of(dialogContext).textTheme.titleLarge,
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '地图由高德地图提供。同意后，显示底图、定位和打点时，'
                  '高德 SDK 会处理设备、网络和位置信息。不用地图就只用列表记店，一样能记。',
                  style: Theme.of(dialogContext).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.warmWash,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const SelectableText(
                    '《高德隐私权政策》\nhttps://lbs.amap.com/pages/privacy/',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          actions: <Widget>[
            TextButton(
              key: const ValueKey<String>('map-consent-deny'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
              ),
              child: const Text('先不用地图'),
            ),
            FilledButton(
              key: const ValueKey<String>('map-consent-allow'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
              ),
              child: const Text('同意，用高德地图'),
            ),
          ],
        ),
      ),
    );
    if (agreed == null) return;
    await widget.consentStore.writeMapConsent(agreed);
    if (!mounted) return;
    setState(() => _mapConsent = agreed);
  }

  /// 只有同意高德隐私说明后，表单和定位才拿得到地图能力。
  MapProvider? get _activeMapProvider =>
      _mapConsent == true ? widget.mapProvider : null;

  void _notifyDataChanged() {
    if (mounted) setState(() => _dataVersion++);
  }

  bool get _hasSettings =>
      (widget.backupService != null && widget.fileGateway != null) ||
      widget.onChangeKey != null;

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          backupService: widget.backupService,
          fileGateway: widget.fileGateway,
          onChangeKey: widget.onChangeKey,
          onRestored: _onBackupRestored,
        ),
      ),
    );
  }

  /// 导入替换成功后，旧照片的解码缓存要丢掉，列表和地图按新记录重读。
  void _onBackupRestored() {
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    if (mounted) setState(() => _dataVersion++);
    unawaited(_reconcileUnlockAfterRestore());
  }

  /// 导入替换成功后重新按新库计数；已解锁的永不回退，未解锁且够十家只静默置位。
  Future<void> _reconcileUnlockAfterRestore() async {
    await _initialUnlockLoad;
    if (!mounted || _unlocked) return;
    List<Shop> shops;
    try {
      shops = await widget.store.getShops();
    } catch (_) {
      return;
    }
    if (!mounted || _unlocked || shops.length < 10) return;
    await _writeUnlockedOnce();
  }

  void _showSavedSnack() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('记下了。')));
  }

  Future<void> _openCreate() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ShopFormPage(
          store: widget.store,
          mapProvider: _activeMapProvider,
          locationCache: widget.locationCache,
          photoStore: widget.photoStore,
        ),
      ),
    );
    if (saved != true || !mounted) return;
    await _initialUnlockLoad;
    if (!mounted) return;
    if (_unlocked) {
      setState(() => _dataVersion++);
      _showSavedSnack();
      return;
    }

    // 落盘之前先让原页拿到最新全量计数。这一轮刷新只回报数量，不自行重试写。
    final refreshed = Completer<int?>();
    _manualRefreshCompleter = refreshed;
    setState(() => _dataVersion++);
    _showSavedSnack();
    final count = await refreshed.future;
    if (!mounted || count == null || count < 10) return;
    final written = await _writeUnlockedOnce();
    if (!mounted || !written || _unlockPrompted) return;
    await _showUnlockDialog();
  }

  Future<void> _showUnlockDialog() async {
    _unlockPrompted = true;
    final go = await showDialog<bool>(
      context: context,
      barrierColor: Colors.transparent,
      useSafeArea: false,
      builder: (BuildContext dialogContext) => RecallUnlockDialog(
        motion: widget.motion ?? RecallMotion.resolve(dialogContext),
      ),
    );
    if (!mounted || go != true) return;
    await _openRecall();
  }

  void _openRecallFrom(Offset origin) {
    _lastRecallOrigin = origin;
    unawaited(_openRecall());
  }

  /// 没有入口坐标（从解锁弹窗直接进来）时，暖墨从标题区晕开。
  Offset _dialogRecallOrigin() {
    final Size size = MediaQuery.sizeOf(context);
    return Offset(size.width * 0.5, size.height * 0.22);
  }

  Future<void> _openRecall() async {
    if (_recallOpening) return;
    _recallOpening = true;
    final Offset origin = _lastRecallOrigin ?? _dialogRecallOrigin();
    final RecallMotion motion = widget.motion ?? RecallMotion.resolve(context);
    final Route<void> route = _RecallRoute(
      motion: motion,
      builder: (_) => RecallPage(
        store: widget.store,
        photoStore: widget.photoStore,
        origin: origin,
        motion: motion,
      ),
    );
    try {
      await Navigator.of(context).push<void>(route);
    } finally {
      _recallOpening = false;
      _lastRecallOrigin = null;
    }
  }

  Widget _buildMapArea() {
    final provider = widget.mapProvider;
    if (provider == null) {
      return const _MapGate(
        icon: Icons.map_outlined,
        title: '地图还没配 Key',
        body: '这个安装包没带高德地图配置。店铺照常记，配好 AMAP_KEY 重新打包后图就会出来。',
      );
    }
    if (!_consentLoaded) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }
    if (_mapConsent == null) {
      return _MapGate(
        icon: Icons.privacy_tip_outlined,
        title: '地图要先征得你同意',
        body: '同意高德地图的隐私说明后，底图、定位和标记点才会出现。',
        actionLabel: '看看隐私说明',
        actionKey: const ValueKey<String>('map-open-consent'),
        onAction: _askConsent,
      );
    }
    if (_mapConsent == false) {
      return _MapGate(
        icon: Icons.location_off_outlined,
        title: '地图先没开',
        body: '你选了先不用地图。记店照常，记录都在「全部」里；想用时点一下，同意后就出现。',
        actionLabel: '重新看看并同意',
        actionKey: const ValueKey<String>('map-open-consent'),
        onAction: _askConsent,
      );
    }
    return MapPage(
      key: ObjectKey(provider),
      store: widget.store,
      provider: provider,
      locationCache: widget.locationCache,
      photoStore: widget.photoStore,
      onChanged: _notifyDataChanged,
      reloadTick: _dataVersion,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: IndexedStack(
        index: _tab == _HomeTab.map ? 0 : 1,
        children: <Widget>[
          _buildMapArea(),
          ShopListPage(
            store: widget.store,
            mapProvider: _activeMapProvider,
            locationCache: widget.locationCache,
            photoStore: widget.photoStore,
            onAdd: _openCreate,
            onChanged: _notifyDataChanged,
            reloadTick: _dataVersion,
            onOpenSettings: _hasSettings ? _openSettings : null,
            recallUnlocked: _unlocked,
            onOpenRecall: _openRecall,
            onOpenRecallAt: _openRecallFrom,
            onShopsLoaded: _onShopsLoaded,
          ),
        ],
      ),
      bottomNavigationBar: _HomeNavBar(
        current: _tab,
        onSelect: (_HomeTab tab) {
          if (tab != _tab) setState(() => _tab = tab);
        },
        onAdd: _openCreate,
      ),
    );
  }
}

/// 回味页的路由。入场交给页内暖墨自己播，路由只管进出这一层。
///
/// 不继承 [PageRoute]：HeroController 会把首帧的 PageRoute 压成 offstage 去量
/// Hero 落点，回味页第一帧就得是能看见的真页面。
class _RecallRoute extends ModalRoute<void> {
  _RecallRoute({required this.motion, required this.builder});

  final RecallMotion motion;
  final WidgetBuilder builder;

  @override
  Duration get transitionDuration =>
      motion.enabled ? const Duration(milliseconds: 300) : Duration.zero;

  @override
  Duration get reverseTransitionDuration =>
      motion.enabled ? const Duration(milliseconds: 300) : Duration.zero;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  bool get opaque => true;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      child;
}

class _HomeNavBar extends StatelessWidget {
  const _HomeNavBar({
    required this.current,
    required this.onSelect,
    required this.onAdd,
  });

  final _HomeTab current;
  final ValueChanged<_HomeTab> onSelect;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.border)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Color(0x123E2C23),
            blurRadius: 18,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 70,
          child: Row(
            children: <Widget>[
              Expanded(
                child: _NavButton(
                  buttonKey: const ValueKey<String>('nav-map'),
                  icon: Icons.map_rounded,
                  label: '地图',
                  selected: current == _HomeTab.map,
                  onTap: () => onSelect(_HomeTab.map),
                ),
              ),
              SizedBox(
                width: 76,
                child: Center(
                  child: Tooltip(
                    message: '记下这口馋',
                    child: Material(
                      color: AppColors.primary,
                      elevation: 3,
                      shadowColor: const Color(0x66D97A4A),
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey<String>('nav-add'),
                        onTap: onAdd,
                        child: const SizedBox(
                          width: 54,
                          height: 54,
                          child: Icon(
                            Icons.add_rounded,
                            color: Colors.white,
                            size: 32,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: _NavButton(
                  buttonKey: const ValueKey<String>('nav-all'),
                  icon: Icons.receipt_long_rounded,
                  label: '全部',
                  selected: current == _HomeTab.all,
                  onTap: () => onSelect(_HomeTab.all),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.primary : AppColors.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: buttonKey,
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? AppColors.warmWash : Colors.transparent,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(icon, size: 23, color: color),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontSize: 14,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MapGate extends StatelessWidget {
  const _MapGate({
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.actionKey,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.fromLTRB(26, 28, 26, 26),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: AppColors.border),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x123E2C23),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 76,
                  height: 76,
                  decoration: const BoxDecoration(
                    color: AppColors.warmWash,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 36, color: AppColors.primary),
                ),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: textTheme.headlineSmall,
                ),
                const SizedBox(height: 10),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.65,
                  ),
                ),
                if (actionLabel != null && onAction != null) ...<Widget>[
                  const SizedBox(height: 22),
                  SizedBox(
                    width: 210,
                    child: FilledButton(
                      key: actionKey,
                      onPressed: onAction,
                      style: warmFilledButtonStyle(),
                      child: Text(actionLabel!),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
