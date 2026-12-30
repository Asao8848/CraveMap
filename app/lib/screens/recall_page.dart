import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/recall_motion.dart';
import '../core/recall_palette.dart';
import '../core/shop_filter.dart';
import '../core/theme.dart';
import '../data/dish_photo_store.dart';
import '../data/models.dart';
import '../data/shop_repository.dart';
import 'xatie_preview_page.dart';

/// 「回味」：只读地翻一翻吃过的店，每次重新取当前全库，随机停在其中一家。
///
/// v0.7.0：旧饭笺纸页 + 从入口小签处晕开的暖墨入场；翻页只动纸笺本身。
class RecallPage extends StatefulWidget {
  const RecallPage({
    super.key,
    required this.store,
    this.photoStore,
    this.random,
    this.origin,
    this.motion,
  });

  final ShopStore store;
  final DishPhotoStore? photoStore;
  final math.Random? random;

  /// 「回味」入口小签在屏幕上的中心（全局坐标），暖墨从这里晕开。
  final Offset? origin;

  /// 显式动效档位；为空时按系统「减弱动态」解析。
  final RecallMotion? motion;

  @override
  State<RecallPage> createState() => _RecallPageState();
}

const Curve _paperCurve = Cubic(0.33, 1, 0.68, 1);

double _seg(double elapsed, double start, double end, Curve curve) {
  final double t = ((elapsed - start) / (end - start)).clamp(0.0, 1.0).toDouble();
  return curve.transform(t);
}

class _RecallPageState extends State<RecallPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final math.Random _random = widget.random ?? math.Random();
  Shop? _current;
  bool _loading = true;
  bool _flipping = false;
  Object? _loadError;
  int _requestToken = 0;

  late final AnimationController _enterController;
  late final AnimationController _flipController;
  late final Listenable _motionListenable;
  RecallMotion? _motion;
  bool _enterScheduled = false;
  final GlobalKey _bodyKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _enterController = AnimationController(vsync: this, value: 1);
    _flipController = AnimationController(vsync: this, value: 1);
    _motionListenable = Listenable.merge(<Listenable>[
      _enterController,
      _flipController,
    ]);
    WidgetsBinding.instance.addObserver(this);
    _flip();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final RecallMotion m = widget.motion ?? RecallMotion.resolve(context);
    _motion = m;
    _enterController.duration = m.enterDuration;
    _flipController.duration = m.flipDuration;
    if (_enterScheduled) return;
    _enterScheduled = true;
    final Offset? origin = widget.origin;
    if (origin != null && m.enabled && m.enterDuration > Duration.zero) {
      _enterController.value = 0;
      _enterController.forward();
    } else {
      _enterController.value = 1;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    if (_enterController.isAnimating) _enterController.value = 1;
    if (_flipController.isAnimating) _flipController.value = 1;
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
    WidgetsBinding.instance.removeObserver(this);
    _requestToken++;
    _enterController.dispose();
    _flipController.dispose();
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
    final RecallMotion? m = _motion;
    if (m != null && m.enabled && m.flipDuration > Duration.zero) {
      _flipController.duration = m.flipDuration;
      _flipController.forward(from: 0);
    } else {
      _flipController.value = 1;
    }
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

  static String _dishCountLabel(int count) {
    const List<String> numerals = <String>[
      '一道',
      '两道',
      '三道',
      '四道',
      '五道',
      '六道',
      '七道',
      '八道',
      '九道',
      '十道',
    ];
    if (count >= 1 && count <= numerals.length) return numerals[count - 1];
    return '$count道';
  }

  // ---------------------------------------------------------------------------
  // 暖墨晕开：身体先被遮住，再从入口位置向外晕出纸笺。
  // ---------------------------------------------------------------------------

  ui.Shader _revealShader(Rect bounds, bool entering) {
    const List<Color> solid = <Color>[Colors.white, Colors.white];
    final Offset? origin = widget.origin;
    if (!entering || origin == null) {
      return ui.Gradient.linear(Offset.zero, const Offset(1, 0), solid);
    }
    final RenderObject? ro = _bodyKey.currentContext?.findRenderObject();
    if (ro is! RenderBox || !ro.hasSize) {
      return ui.Gradient.linear(Offset.zero, const Offset(1, 0), solid);
    }
    final Size size = ro.size;
    final Offset center = ro.globalToLocal(origin);
    final double diag = math.sqrt(
      size.width * size.width + size.height * size.height,
    );
    final double t = _seg(
      _enterController.value * 520.0,
      0,
      480,
      Curves.easeOutCubic,
    );
    final double r = t * (diag + 60);
    const Color clear = Color(0x00FFFFFF);
    if (r <= 52) {
      return ui.Gradient.radial(
        center,
        math.max(r, 1),
        const <Color>[Colors.white, clear],
        const <double>[0, 1],
      );
    }
    return ui.Gradient.radial(
      center,
      r,
      const <Color>[Colors.white, Colors.white, clear],
      <double>[0, (r - 52) / r, 1],
    );
  }

  // ---------------------------------------------------------------------------
  // 小引
  // ---------------------------------------------------------------------------

  Widget _buildKicker(double elapsed) {
    final double t = _seg(elapsed, 160, 360, Curves.easeOutCubic);
    return Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, 6 * (1 - t)),
        child: const _PaintedText(
          '翻到哪顿，算哪顿',
          center: true,
          style: TextStyle(
            fontFamily: kDisplayFont,
            fontSize: 12.5,
            height: 1.2,
            letterSpacing: 2.4,
            color: Color(0xFFA38C7B),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 纸笺
  // ---------------------------------------------------------------------------

  Widget _buildPaper(Shop shop, double elapsed, double flipT) {
    final String? dateText = _formatCreatedAt(shop.createdAt);
    final String? verdict = verdictLabel(shop.verdict);
    final String? note = shop.note;
    final List<String> companions = normalizeCompanions(shop.companions);

    final double paperT = _seg(elapsed, 80, 480, _paperCurve);
    final double opacity = (paperT * (0.55 + 0.45 * flipT))
        .clamp(0.0, 1.0)
        .toDouble();
    final double dy = 18 * (1 - paperT) + 6 * (1 - flipT);
    final double scale = 0.975 + 0.025 * paperT;

    return SingleChildScrollView(
      key: const ValueKey<String>('recall-scroll'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 128),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildKicker(elapsed),
              const SizedBox(height: 12),
              Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.scale(
                    scale: scale,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        Positioned(
                          left: 10,
                          right: 10,
                          top: 12,
                          bottom: -10,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: RecallPalette.backPageDeep,
                              borderRadius: BorderRadius.circular(28),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 5,
                          right: 5,
                          top: 6,
                          bottom: -5,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: RecallPalette.backPage,
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: RecallPalette.backPageBorder,
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: double.infinity,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: AppColors.card,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: RecallPalette.paperBorder,
                            ),
                            boxShadow: const <BoxShadow>[
                              BoxShadow(
                                color: RecallPalette.paperShadow,
                                blurRadius: 32,
                                offset: Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              _buildHeader(
                                shop,
                                dateText,
                                verdict,
                                elapsed,
                              ),
                              _buildBody(
                                shop,
                                note,
                                companions,
                                verdict,
                                elapsed,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    Shop shop,
    String? dateText,
    String? verdict,
    double elapsed,
  ) {
    return _RecallPhoto(
      reference: shop.tablePhotoPath,
      photoStore: widget.photoStore,
      tag: 'table',
      height: 212,
      builder: (BuildContext context, Uint8List? bytes) {
        if (bytes == null) {
          return _buildSlip(shop, dateText, verdict, elapsed);
        }
        return _buildPhotoHeader(shop, dateText, verdict, elapsed, bytes);
      },
    );
  }

  /// 无同席照时的题签：暖色纸签上落日期与店名，馋度印压在右下角。
  Widget _buildSlip(
    Shop shop,
    String? dateText,
    String? verdict,
    double elapsed,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              RecallPalette.slipTop,
              RecallPalette.slipMid,
              RecallPalette.slipBottom,
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0x3DB47850)),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.only(right: verdict != null ? 60 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const _PaintedText(
                    '那天',
                    style: TextStyle(
                      fontFamily: kDisplayFont,
                      fontSize: 11.5,
                      letterSpacing: 3,
                      height: 1.3,
                      color: RecallPalette.kicker,
                    ),
                  ),
                  if (dateText != null)
                    Text(
                      dateText,
                      key: const ValueKey<String>('recall-shop-date'),
                      style: const TextStyle(
                        fontFamily: kDisplayFont,
                        fontSize: 39,
                        fontWeight: FontWeight.w500,
                        height: 1.15,
                        color: RecallPalette.slipDate,
                      ),
                    ),
                  Text(
                    shop.name,
                    key: const ValueKey<String>('recall-shop-name'),
                    style: const TextStyle(
                      fontFamily: kDisplayFont,
                      fontSize: 28,
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            if (verdict != null)
              Positioned(
                right: -2,
                bottom: -12,
                child: _buildBigSeal(verdict, shop.verdict, elapsed),
              ),
          ],
        ),
      ),
    );
  }

  /// 有同席照时：照片压满纸头，底部压暗后落一行题字，店名与日期在照片下。
  Widget _buildPhotoHeader(
    Shop shop,
    String? dateText,
    String? verdict,
    double elapsed,
    Uint8List bytes,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(27)),
          child: SizedBox(
            height: 212,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Image.memory(
                  bytes,
                  key: const ValueKey<String>('recall-photo-table'),
                  width: double.infinity,
                  height: 212,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 104,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[Color(0x002A1810), Color(0x992A1810)],
                      ),
                    ),
                  ),
                ),
                const Positioned(
                  left: 20,
                  bottom: 16,
                  child: _PaintedText(
                    '那晚的同席照',
                    style: TextStyle(
                      fontFamily: kDisplayFont,
                      fontSize: 12,
                      letterSpacing: 2.2,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFFFF1DF),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 0),
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Padding(
                padding: EdgeInsets.only(right: verdict != null ? 60 : 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 18,
                          height: 2,
                          decoration: BoxDecoration(
                            color: RecallPalette.kicker,
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (dateText != null)
                          Flexible(
                            child: Text(
                              dateText,
                              key: const ValueKey<String>('recall-shop-date'),
                              style: const TextStyle(
                                fontFamily: kDisplayFont,
                                fontSize: 13,
                                letterSpacing: 1.4,
                                fontWeight: FontWeight.w500,
                                height: 1.4,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      shop.name,
                      key: const ValueKey<String>('recall-shop-name'),
                      style: const TextStyle(
                        fontFamily: kDisplayFont,
                        fontSize: 32,
                        fontWeight: FontWeight.w500,
                        height: 1.28,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              if (verdict != null)
                Positioned(
                  right: -4,
                  top: -28,
                  child: _buildBigSeal(verdict, shop.verdict, elapsed),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBigSeal(String label, int? verdict, double elapsed) {
    final double t = _seg(elapsed, 240, 480, Curves.easeOutCubic);
    return Opacity(
      opacity: t.clamp(0.0, 1.0).toDouble(),
      child: Transform.rotate(
        angle: (-10 + 6 * t) * math.pi / 180,
        child: Transform.scale(
          scale: 1.12 - 0.12 * t,
          child: Container(
            width: 66,
            height: 66,
            padding: const EdgeInsets.all(6),
            decoration: recallSealDecoration(verdict, dish: false),
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: const TextStyle(
                  fontFamily: kDisplayFont,
                  fontSize: 23,
                  fontWeight: FontWeight.w600,
                  height: 1,
                  color: RecallPalette.sealText,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    Shop shop,
    String? note,
    List<String> companions,
    String? verdict,
    double elapsed,
  ) {
    final List<Dish> dishes = shop.dishes;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (note != null && note.isNotEmpty)
            Container(
              width: double.infinity,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    RecallPalette.noteTop,
                    RecallPalette.noteBottom,
                  ],
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Stack(
                children: <Widget>[
                  const Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 3,
                    child: ColoredBox(color: RecallPalette.noteBar),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 15, 16, 15),
                    child: Text(
                      note,
                      key: const ValueKey<String>('recall-shop-note'),
                      style: const TextStyle(
                        fontFamily: 'NotoSerifSC',
                        fontSize: 16,
                        height: 1.86,
                        color: RecallPalette.noteInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (companions.isNotEmpty) _buildCompanions(companions),
          if (dishes.isNotEmpty) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 26, bottom: 14),
              child: Row(
                children: <Widget>[
                  const _PaintedText(
                    '那天的菜',
                    style: TextStyle(
                      fontFamily: kDisplayFont,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: SizedBox(
                      height: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: <Color>[
                              Color(0xFFE7D3C1),
                              Color(0x00E7D3C1),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _PaintedText(
                    _dishCountLabel(dishes.length),
                    style: const TextStyle(
                      fontFamily: kDisplayFont,
                      fontSize: 12.5,
                      height: 1.3,
                      color: RecallPalette.faintInk,
                    ),
                  ),
                ],
              ),
            ),
            for (var i = 0; i < dishes.length; i++)
              _buildDish(dishes[i], i, i == dishes.length - 1, elapsed),
          ],
        ],
      ),
    );
  }

  Widget _buildCompanions(List<String> companions) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          const _PaintedText(
            '同席',
            style: TextStyle(
              fontFamily: kDisplayFont,
              fontSize: 12.5,
              letterSpacing: 1.6,
              height: 1.3,
              color: RecallPalette.faintInk,
            ),
          ),
          for (final String name in companions)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 5, 12, 5),
              decoration: BoxDecoration(
                color: AppColors.softGreen,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 5,
                    height: 5,
                    decoration: const BoxDecoration(
                      color: RecallPalette.companionDot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      name,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                        color: RecallPalette.companionInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDish(Dish dish, int index, bool isLast, double elapsed) {
    final String? verdict = verdictLabel(dish.verdict);
    final String? note = dish.note;
    final String number = (index + 1).toString().padLeft(2, '0');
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
            height: 172,
            builder: (BuildContext context, Uint8List? bytes) {
              if (bytes == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.memory(
                    bytes,
                    key: ValueKey<String>('recall-photo-dish-$index'),
                    width: double.infinity,
                    height: 172,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              );
            },
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: RecallPalette.dishNumBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: _PaintedText(
                  number,
                  style: const TextStyle(
                    fontFamily: kDisplayFont,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    color: RecallPalette.dishNumInk,
                  ),
                ),
              ),
              Text(
                dish.name,
                style: const TextStyle(
                  fontFamily: kDisplayFont,
                  fontSize: 22,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                  color: AppColors.textPrimary,
                ),
              ),
              if (verdict != null) _buildDishSeal(dish.verdict, verdict),
            ],
          ),
          if (note != null && note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(
                note,
                style: const TextStyle(
                  fontFamily: 'NotoSerifSC',
                  fontSize: 15,
                  height: 1.8,
                  color: RecallPalette.dishNoteInk,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDishSeal(int? verdict, String label) {
    return Transform.rotate(
      angle: -2.5 * math.pi / 180,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: recallSealDecoration(verdict, dish: true),
        child: Text(
          label,
          style: const TextStyle(
            fontFamily: kDisplayFont,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: RecallPalette.sealText,
            height: 1.3,
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 底部纸筏：次按钮「留一帖」在左，主按钮「再翻一个」在右，类型锁死不变。
  // ---------------------------------------------------------------------------

  Widget _buildActions(double elapsed, bool entering) {
    final double barT = _seg(elapsed, 180, 520, Curves.easeOutCubic);
    return IgnorePointer(
      ignoring: entering,
      child: Opacity(
        opacity: barT,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - barT)),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xF7FFF9F1),
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: const Color(0xFFF0E1D2)),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x1F3E2C23),
                      blurRadius: 24,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey<String>('recall-xatie-button'),
                        onPressed: _openXatie,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          foregroundColor: const Color(0xFF8C5439),
                          side: const BorderSide(
                            color: Color(0xFFD9C2AE),
                            width: 1.2,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 14,
                          ),
                          minimumSize: const Size.fromHeight(52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(Icons.bookmark_border, size: 18),
                              SizedBox(width: 6),
                              Text('留一帖'),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey<String>('recall-next-button'),
                        onPressed: _flip,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: RecallPalette.clay,
                          foregroundColor: Colors.white,
                          side: BorderSide.none,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 14,
                          ),
                          minimumSize: const Size.fromHeight(52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(Icons.refresh_rounded, size: 18),
                              SizedBox(width: 6),
                              Text('再翻一个'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 空态 / 初始错误 / 载入
  // ---------------------------------------------------------------------------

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
    final RecallMotion motion = _motion ?? RecallMotion.standard;
    return AnimatedBuilder(
      animation: _motionListenable,
      builder: (BuildContext context, Widget? _) {
        final Shop? shop = _current;
        final double elapsed = _enterController.value * 520.0;
        final bool entering =
            widget.origin != null &&
            motion.enabled &&
            _enterController.value < 1;
        final double flipT = _flipController.value;

        Widget content;
        if (shop != null) {
          content = _buildPaper(shop, elapsed, flipT);
        } else if (_loading) {
          content = const Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          );
        } else if (_loadError != null) {
          content = _buildInitialError();
        } else {
          content = _buildEmpty();
        }

        final Widget body = ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (Rect bounds) => _revealShader(bounds, entering),
          child: Stack(
            key: _bodyKey,
            fit: StackFit.expand,
            children: <Widget>[
              content,
              if (entering)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {},
                  ),
                ),
            ],
          ),
        );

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
          bottomNavigationBar: shop == null
              ? null
              : _buildActions(elapsed, entering),
        );
      },
    );
  }
}

/// 绘制出来的题字／序号：不是 [Text]，不进无障碍文字树，也不随系统字号撑破版式。
class _PaintedText extends StatelessWidget {
  const _PaintedText(this.text, {required this.style, this.center = false});

  final String text;
  final TextStyle style;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final TextPainter measurer = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final Size size = measurer.size;
    measurer.dispose();
    final CustomPaint paint = CustomPaint(
      size: size,
      painter: _PaintedTextPainter(text: text, style: style),
    );
    if (!center) return paint;
    return Center(child: paint);
  }
}

class _PaintedTextPainter extends CustomPainter {
  const _PaintedTextPainter({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    painter.paint(canvas, Offset.zero);
    painter.dispose();
  }

  @override
  bool shouldRepaint(covariant _PaintedTextPainter oldDelegate) {
    return oldDelegate.text != text || oldDelegate.style != style;
  }
}

/// 只读 `photos/` 下的一张图：安全路径、非空、真能解码才显示，其余一律按无图收起。
class _RecallPhoto extends StatefulWidget {
  const _RecallPhoto({
    required this.reference,
    required this.photoStore,
    required this.tag,
    required this.height,
    this.builder,
  });

  final String? reference;
  final DishPhotoStore? photoStore;
  final String tag;
  final double height;
  final Widget Function(BuildContext, Uint8List?)? builder;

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
        if (!root.existsSync()) return null;
        final canonicalRoot = root.resolveSymbolicLinksSync();
        if (!file.existsSync()) return null;
        final resolved = file.resolveSymbolicLinksSync();
        final parent = File(resolved).parent.resolveSymbolicLinksSync();
        if (parent != canonicalRoot) return null;
        file = File(resolved);
      } else if (!file.existsSync()) {
        return null;
      }
      final stat = file.statSync();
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
    final builder = widget.builder;
    if (builder != null) return builder(context, bytes);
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
