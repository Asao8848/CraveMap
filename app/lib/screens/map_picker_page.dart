import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/location_cache.dart';
import '../core/theme.dart';
import '../map/map_provider.dart';

/// 录入时的地图选点：可以拖地图、搜店名带出坐标，也可以用当前定位。
class MapPickerPage extends StatefulWidget {
  const MapPickerPage({
    super.key,
    required this.provider,
    required this.initial,
    this.initialKeyword = '',
    this.locationCache,
  });

  final MapProvider provider;
  final LatLng initial;
  final String initialKeyword;
  final LocationCache? locationCache;

  @override
  State<MapPickerPage> createState() => _MapPickerPageState();
}

class _MapPickerPageState extends State<MapPickerPage> {
  late final TextEditingController _searchController;
  Timer? _debounce;
  final Map<String, List<PlaceCandidate>> _cache =
      <String, List<PlaceCandidate>>{};

  late LatLng _center;
  String? _knownAddress;
  String? _knownName;
  List<PlaceCandidate>? _results;
  bool _searching = false;
  String? _searchError;
  String _lastRequested = '';
  int _searchToken = 0;
  bool _locating = false;
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    _center = widget.initial;
    _searchController = TextEditingController(text: widget.initialKeyword);
    if (widget.initialKeyword.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _search(widget.initialKeyword);
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final keyword = value.trim();
    if (keyword.isEmpty) {
      _searchToken++;
      setState(() {
        _results = null;
        _searching = false;
        _searchError = null;
        _lastRequested = '';
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _search(keyword);
    });
  }

  void _submitSearch() {
    _debounce?.cancel();
    FocusManager.instance.primaryFocus?.unfocus();
    final keyword = _searchController.text.trim();
    if (keyword.isNotEmpty) _search(keyword, force: true);
  }

  Future<void> _search(String rawKeyword, {bool force = false}) async {
    final keyword = rawKeyword.trim();
    if (keyword.isEmpty) return;
    final cached = _cache[keyword];
    if (cached != null && !force) {
      _searchToken++;
      setState(() {
        _results = cached;
        _searching = false;
        _searchError = null;
        _lastRequested = keyword;
      });
      return;
    }
    if (!force && _searching && _lastRequested == keyword) return;
    final token = ++_searchToken;
    setState(() {
      _searching = true;
      _searchError = null;
      _lastRequested = keyword;
    });
    try {
      final places = await widget.provider.searchPlaces(keyword);
      if (!mounted || token != _searchToken) return;
      _cache[keyword] = places;
      setState(() {
        _results = places;
        _searching = false;
        _searchError = null;
      });
    } on MapException catch (error) {
      if (!mounted || token != _searchToken) return;
      setState(() {
        _results = const <PlaceCandidate>[];
        _searching = false;
        _searchError = error.message;
      });
    } catch (_) {
      if (!mounted || token != _searchToken) return;
      setState(() {
        _results = const <PlaceCandidate>[];
        _searching = false;
        _searchError = '没搜成，稍后再试，或者直接拖地图选点。';
      });
    }
  }

  Future<void> _moveCamera(LatLng target) async {
    final provider = widget.provider;
    try {
      if (provider is MapPickerCameraControl) {
        await (provider as MapPickerCameraControl).movePickerTo(
          target,
          zoom: 17,
        );
      } else if (provider is MapCameraControl) {
        await (provider as MapCameraControl).moveTo(target, zoom: 17);
      }
    } catch (_) {
      // 镜头没动成，点本身已经记下；以用户确认的那一点为准。
    }
  }

  void _chooseCandidate(PlaceCandidate candidate) {
    _debounce?.cancel();
    _searchToken++;
    FocusManager.instance.primaryFocus?.unfocus();
    final address = candidate.address?.trim();
    setState(() {
      _center = candidate.location;
      _knownAddress = (address == null || address.isEmpty) ? null : address;
      _knownName = candidate.name.trim().isEmpty ? null : candidate.name.trim();
      _results = null;
      _searching = false;
      _searchError = null;
    });
    _searchController.value = TextEditingValue(
      text: candidate.name,
      selection: TextSelection.collapsed(offset: candidate.name.length),
    );
    _moveCamera(candidate.location);
  }

  void _onMapCenterChanged(PickedPlace place) {
    // 搜索选中或定位后，我们主动移了镜头；回到同一点的回调不算用户改选。
    // 原生镜头回传会带浮点尾差，按厘米级容差认作同一点。
    if (_sameSpot(place.location, _center)) return;
    final address = place.address?.trim();
    setState(() {
      _center = place.location;
      _knownAddress = (address == null || address.isEmpty) ? null : address;
      _knownName = place.name?.trim().isEmpty ?? true
          ? null
          : place.name!.trim();
    });
  }

  Future<void> _locate() async {
    if (_locating || _confirming) return;
    setState(() => _locating = true);
    try {
      final position = await widget.provider.locate();
      if (!mounted) return;
      try {
        await widget.locationCache?.saveLastLocation(position);
      } catch (_) {
        // 缓存写不上不影响这次选点。
      }
      if (!mounted) return;
      _debounce?.cancel();
      _searchToken++;
      _searchController.clear();
      setState(() {
        _center = position;
        _knownAddress = null;
        _knownName = null;
        _results = null;
        _searching = false;
        _searchError = null;
      });
      await _moveCamera(position);
    } on MapException catch (error) {
      if (mounted) _toast(error.message);
    } catch (_) {
      if (mounted) _toast('这次没定上位，稍后再试。');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _confirm() async {
    if (_confirming || _locating) return;
    final center = _center;
    var address = _knownAddress;
    final name = _knownName;
    setState(() => _confirming = true);
    if (address == null) {
      final provider = widget.provider;
      if (provider is MapReverseGeocoder) {
        try {
          final described = await (provider as MapReverseGeocoder).describe(
            center,
          );
          final trimmed = described?.trim();
          if (trimmed != null && trimmed.isNotEmpty) address = trimmed;
        } catch (_) {
          // 认不出地址就算了，不拦着把坐标准确记下来。
        }
      }
    }
    if (!mounted) return;
    Navigator.of(context)
        .pop(PickedPlace(location: center, address: address, name: name));
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Widget _buildSearchPanel() {
    final results = _results;
    final showPanel = _searching || _searchError != null || results != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Material(
          color: AppColors.card,
          elevation: 3,
          shadowColor: const Color(0x333E2C23),
          borderRadius: BorderRadius.circular(18),
          child: TextField(
            key: const ValueKey<String>('place-search-field'),
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onChanged: _onSearchChanged,
            onSubmitted: (_) => _submitSearch(),
            decoration:
                warmInputDecoration(
                  label: '搜店名',
                  hint: '比如：巷口牛肉面',
                  suffixIcon: IconButton(
                    key: const ValueKey<String>('place-search-button'),
                    tooltip: '搜一下',
                    onPressed: _submitSearch,
                    icon: const Icon(Icons.search_rounded),
                    color: AppColors.primary,
                  ),
                ).copyWith(
                  filled: false,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: const BorderSide(color: AppColors.card),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 1.4,
                    ),
                  ),
                ),
          ),
        ),
        if (showPanel) ...<Widget>[
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(maxHeight: 250),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x143E2C23),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: _buildSearchBody(results),
          ),
        ],
      ],
    );
  }

  Widget _buildSearchBody(List<PlaceCandidate>? results) {
    if (_searching && results == null) {
      return const Padding(
        padding: EdgeInsets.all(14),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            ),
            SizedBox(width: 12),
            Text(
              '正在找带坐标的店…',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
          ],
        ),
      );
    }
    final error = _searchError;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: Text(
          error,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 14,
            height: 1.5,
          ),
        ),
      );
    }
    if (results == null || results.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(14),
        child: Text(
          '没找到这家店，换个关键词试试；也可以直接拖地图选点。',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 14,
            height: 1.5,
          ),
        ),
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: results.length,
      separatorBuilder: (_, _) =>
          const Divider(height: 1, color: AppColors.border),
      itemBuilder: (BuildContext context, int index) {
        final place = results[index];
        final address = place.address?.trim();
        // 外层结果卡片有自己的底色；给每行单独的 Material 承接水波和点击。
        return Material(
          type: MaterialType.transparency,
          child: ListTile(
            key: ValueKey<String>('place-candidate-$index'),
            dense: true,
            leading: const Icon(
              Icons.storefront_outlined,
              color: AppColors.primary,
              size: 22,
            ),
            title: Text(
              place.name,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: (address == null || address.isEmpty)
                ? null
                : Text(
                    address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
            onTap: () => _chooseCandidate(place),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final knownName = _knownName;
    final knownAddress = _knownAddress;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const BackButton(color: AppColors.textPrimary),
        title: const Text('在地图上选位置'),
        titleTextStyle: textTheme.headlineSmall,
        centerTitle: false,
      ),
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: widget.provider.buildPicker(
              initial: widget.initial,
              onPicked: _onMapCenterChanged,
            ),
          ),
          const IgnorePointer(
            child: Align(
              alignment: Alignment.center,
              child: Padding(
                padding: EdgeInsets.only(bottom: 34),
                child: Icon(
                  Icons.location_pin,
                  size: 50,
                  color: AppColors.primary,
                  shadows: <Shadow>[
                    Shadow(color: Color(0x66FFFFFF), blurRadius: 6),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              top: false,
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: _buildSearchPanel(),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.border),
                    boxShadow: const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x1F3E2C23),
                        blurRadius: 18,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Icon(
                              Icons.location_on_outlined,
                              size: 21,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  knownName ?? '地图中心这个点',
                                  style: textTheme.titleMedium,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  knownAddress ?? '拖地图，把中心对准店门口；也可以搜店名或点右下角定位。',
                                  style: textTheme.bodySmall?.copyWith(
                                    fontSize: 13,
                                    height: 1.45,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${_center.latitude.toStringAsFixed(5)}, '
                                  '${_center.longitude.toStringAsFixed(5)}',
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 12,
                                    fontFeatures: <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const ValueKey<String>(
                                'picker-locate-button',
                              ),
                              onPressed: (_locating || _confirming)
                                  ? null
                                  : _locate,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.primary,
                                side: const BorderSide(color: AppColors.border),
                                minimumSize: const Size.fromHeight(48),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: _locating
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppColors.primary,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.my_location_rounded,
                                      size: 18,
                                    ),
                              label: Text(_locating ? '定位中…' : '用当前定位'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              key: const ValueKey<String>(
                                'confirm-picked-location-button',
                              ),
                              onPressed: (_locating || _confirming)
                                  ? null
                                  : _confirm,
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor: const Color(
                                  0xFFE7D3C5,
                                ),
                                minimumSize: const Size.fromHeight(48),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: _confirming
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.check_rounded, size: 19),
                              label: Text(_confirming ? '正在记下…' : '用这个位置'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

bool _sameSpot(LatLng a, LatLng b) =>
    (a.latitude - b.latitude).abs() <= 1e-7 &&
    (a.longitude - b.longitude).abs() <= 1e-7;
