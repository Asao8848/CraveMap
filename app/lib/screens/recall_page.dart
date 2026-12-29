import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/shop_filter.dart';
import '../core/theme.dart';
import '../data/dish_photo_store.dart';
import '../data/models.dart';
import '../data/shop_repository.dart';
import 'xatie_preview_page.dart';

/// 「回味」：只读地翻一翻吃过的店，每次重新取当前全库，随机停在其中一家。
class RecallPage extends StatefulWidget {
  const RecallPage({
    super.key,
    required this.store,
    this.photoStore,
    this.random,
  });

  final ShopStore store;
  final DishPhotoStore? photoStore;
  final math.Random? random;

  @override
  State<RecallPage> createState() => _RecallPageState();
}

class _RecallPageState extends State<RecallPage> {
  late final math.Random _random = widget.random ?? math.Random();
  Shop? _current;
  bool _loading = true;
  bool _flipping = false;
  Object? _loadError;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _flip();
  }

  @override
  void didUpdateWidget(covariant RecallPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.store, widget.store)) {
      _requestToken++;
      _current = null;
      _loading = true;
      _flipping = false;
      _loadError = null;
      _flip();
    }
  }

  @override
  void dispose() {
    _requestToken++;
    super.dispose();
  }

  static bool _sameShop(Shop a, Shop b) {
    if (a.id != null && b.id != null) return a.id == b.id;
    return identical(a, b);
  }

  Future<void> _flip() async {
    if (_flipping) return;
    final token = ++_requestToken;
    setState(() {
      _flipping = true;
      if (_current == null) _loading = true;
      _loadError = null;
    });

    List<Shop> shops;
    try {
      shops = await widget.store.getShops();
    } catch (error) {
      if (!mounted || token != _requestToken) return;
      setState(() {
        _flipping = false;
        _loading = false;
        if (_current == null) _loadError = error;
      });
      return;
    }
    if (!mounted || token != _requestToken) return;

    final previous = _current;
    Shop? next;
    if (shops.isNotEmpty) {
      var candidates = previous == null
          ? shops
          : shops
                .where((Shop shop) => !_sameShop(shop, previous))
                .toList(growable: false);
      if (candidates.isEmpty) candidates = shops;
      final index = _random.nextInt(candidates.length);
      next = candidates[index];
    }
    setState(() {
      _current = next;
      _flipping = false;
      _loading = false;
      _loadError = null;
    });
  }

  Future<void> _openXatie() async {
    final shop = _current;
    if (shop == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            XatiePreviewPage(shop: shop, photoStore: widget.photoStore),
      ),
    );
  }

  static String? _formatCreatedAt(int? millisecondsSinceEpoch) {
    if (millisecondsSinceEpoch == null || millisecondsSinceEpoch <= 0) {
      return null;
    }
    try {
      final date = DateTime.fromMillisecondsSinceEpoch(
        millisecondsSinceEpoch,
      );
      final year = date.year.toString().padLeft(4, '0');
      final month = date.month.toString().padLeft(2, '0');
      final day = date.day.toString().padLeft(2, '0');
      return '$year.$month.$day';
    } catch (_) {
      return null;
    }
  }

  Widget _verdictPill(String label, {required bool prominent}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
      decoration: BoxDecoration(
        color: prominent ? AppColors.primary : AppColors.warmWash,
        borderRadius: BorderRadius.circular(999),
        border: prominent
            ? null
            : Border.all(color: AppColors.border),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: prominent ? Colors.white : AppColors.primary,
          fontSize: prominent ? 13.5 : 13,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
      ),
    );
  }

  Widget _buildCompanions(List<String> companions) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final name in companions)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.softGreen,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                name,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDish(Dish dish, int index, bool isLast) {
    final verdict = verdictLabel(dish.verdict);
    final note = dish.note;
    return Padding(
      key: ValueKey<String>('recall-dish-$index'),
      padding: EdgeInsets.only(bottom: isLast ? 0 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _RecallPhoto(
            reference: dish.photoPath,
            photoStore: widget.photoStore,
            tag: 'dish-$index',
            height: 168,
          ),
          Text(
            dish.name,
            style: const TextStyle(
              fontFamily: kDisplayFont,
              fontSize: 22,
              height: 1.35,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
          if (verdict != null)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: _verdictPill(verdict, prominent: false),
            ),
          if (note != null && note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(
                note,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15.5,
                  height: 1.75,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPaper(Shop shop) {
    final dateText = _formatCreatedAt(shop.createdAt);
    final verdict = verdictLabel(shop.verdict);
    final note = shop.note;
    final companions = normalizeCompanions(shop.companions);

    return SingleChildScrollView(
      key: const ValueKey<String>('recall-scroll'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      physics: const AlwaysScrollableScrollPhysics(),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 26),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(28),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _RecallPhoto(
                  reference: shop.tablePhotoPath,
                  photoStore: widget.photoStore,
                  tag: 'table',
                  height: 196,
                ),
                Text(
                  shop.name,
                  key: const ValueKey<String>('recall-shop-name'),
                  style: const TextStyle(
                    fontFamily: kDisplayFont,
                    fontSize: 30,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
                if (dateText != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      dateText,
                      key: const ValueKey<String>('recall-shop-date'),
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13.5,
                        letterSpacing: 0.6,
                        height: 1.4,
                      ),
                    ),
                  ),
                if (verdict != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 13),
                    child: _verdictPill(verdict, prominent: true),
                  ),
                if (note != null && note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Text(
                      note,
                      key: const ValueKey<String>('recall-shop-note'),
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        height: 1.8,
                      ),
                    ),
                  ),
                if (companions.isNotEmpty) _buildCompanions(companions),
                if (shop.dishes.isNotEmpty) ...<Widget>[
                  const Padding(
                    padding: EdgeInsets.only(top: 24, bottom: 20),
                    child: Divider(height: 1, color: AppColors.border),
                  ),
                  for (var i = 0; i < shop.dishes.length; i++)
                    _buildDish(
                      shop.dishes[i],
                      i,
                      i == shop.dishes.length - 1,
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActions() {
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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey<String>('recall-next-button'),
                  onPressed: _flip,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primary, width: 1.3),
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('再翻一个'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: const ValueKey<String>('recall-xatie-button'),
                  onPressed: _openXatie,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('留一帖'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return SafeArea(
      child: Center(
        child: Padding(
          key: const ValueKey<String>('recall-empty-state'),
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(
                  color: AppColors.warmWash,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.local_cafe_outlined,
                  size: 34,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                '这里还没有能翻的店。',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                '记下的店，会在这里等你回头翻。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  height: 1.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInitialError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.hourglass_empty_rounded,
              size: 36,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: 14),
            Text(
              '这回没翻出来，歇一下再试。',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              key: const ValueKey<String>('recall-retry-button'),
              onPressed: _flip,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text('再翻一个'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shop = _current;
    Widget body;
    if (shop != null) {
      body = _buildPaper(shop);
    } else if (_loading) {
      body = const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    } else if (_loadError != null) {
      body = _buildInitialError();
    } else {
      body = _buildEmpty();
    }
    return Scaffold(
      key: const ValueKey<String>('recall-page'),
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leading: IconButton(
          key: const ValueKey<String>('recall-back-button'),
          tooltip: '返回',
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          '回味',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontFamily: kDisplayFont,
            letterSpacing: 2,
          ),
        ),
      ),
      body: body,
      bottomNavigationBar: shop == null ? null : _buildActions(),
    );
  }
}

/// 只读 `photos/` 下的一张图：安全路径、非空、真能解码才显示，其余一律按无图收起。
class _RecallPhoto extends StatefulWidget {
  const _RecallPhoto({
    required this.reference,
    required this.photoStore,
    required this.tag,
    required this.height,
  });

  final String? reference;
  final DishPhotoStore? photoStore;
  final String tag;
  final double height;

  @override
  State<_RecallPhoto> createState() => _RecallPhotoState();
}

class _RecallPhotoState extends State<_RecallPhoto> {
  Uint8List? _bytes;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _RecallPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reference != widget.reference ||
        !identical(oldWidget.photoStore, widget.photoStore)) {
      _bytes = null;
      _load();
    }
  }

  @override
  void dispose() {
    _token++;
    super.dispose();
  }

  Future<void> _load() async {
    final token = ++_token;
    final bytes = await _readVerified(widget.reference, widget.photoStore);
    if (!mounted || token != _token) return;
    setState(() => _bytes = bytes);
  }

  static bool _isSafeReference(String value) {
    const prefix = 'photos/';
    if (!value.startsWith(prefix)) return false;
    final name = value.substring(prefix.length);
    if (name.isEmpty || name == '.' || name == '..') return false;
    for (final unit in name.codeUnits) {
      if (unit < 0x20 || unit == 0x7F) return false;
    }
    return !name.contains('/') &&
        !name.contains(r'\') &&
        !name.contains(':') &&
        !name.contains('*') &&
        !name.contains('?') &&
        !name.contains('"') &&
        !name.contains('<') &&
        !name.contains('>') &&
        !name.contains('|');
  }

  static Future<Uint8List?> _readVerified(
    String? reference,
    DishPhotoStore? store,
  ) async {
    if (reference == null || store == null) return null;
    final normalized = reference.trim();
    if (!_isSafeReference(normalized)) return null;
    try {
      final raw = store.localPath(normalized);
      if (raw == null || raw.isEmpty) return null;
      File file = File(raw);
      if (store is FileDishPhotoStore) {
        final root = Directory(store.photosDirectory.path);
        if (!await root.exists()) return null;
        final canonicalRoot = await root.resolveSymbolicLinks();
        if (!await file.exists()) return null;
        final resolved = await file.resolveSymbolicLinks();
        final parent = await File(resolved).parent.resolveSymbolicLinks();
        if (parent != canonicalRoot) return null;
        file = File(resolved);
      } else if (!await file.exists()) {
        return null;
      }
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
        return null;
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || !await _canDecode(bytes)) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _canDecode(Uint8List bytes) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      image = frame.image;
      return image.width > 0 && image.height > 0;
    } catch (_) {
      return false;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Image.memory(
          bytes,
          key: ValueKey<String>('recall-photo-${widget.tag}'),
          width: double.infinity,
          height: widget.height,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
