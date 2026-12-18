import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:food_map/app.dart';
import 'package:food_map/core/geo.dart';
import 'package:food_map/core/location_cache.dart';
import 'package:food_map/core/map_consent_store.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/map/map_provider.dart';

import 'support/fakes.dart';

const _origin = LatLng(31.2304, 121.4737);
const _near = LatLng(31.2314, 121.4737);
const _middle = LatLng(31.2424, 121.4737);
const _far = LatLng(31.2664, 121.4737);

List<Shop> _seedShops() => const <Shop>[
  Shop(
    id: 1,
    name: '巷口牛肉面',
    lat: 31.2304,
    lng: 121.4737,
    address: '和平路 12 号',
    category: '面馆',
    verdict: 3,
    note: '周末要排队。',
    dishes: <Dish>[Dish(id: 1, name: '红烧牛肉面', verdict: 3)],
  ),
  Shop(
    id: 2,
    name: '还没定位的豆花店',
    dishes: <Dish>[Dish(id: 2, name: '冰豆花')],
  ),
];

List<Shop> _nearbyShops() => const <Shop>[
  Shop(
    id: 3,
    name: '远一点的烧烤',
    lat: 31.2664,
    lng: 121.4737,
    category: '烧烤',
    dishes: <Dish>[Dish(name: '烤茄子', verdict: 2)],
  ),
  Shop(id: 4, name: '没定位的豆花店', note: '路过再补位置'),
  Shop(
    id: 1,
    name: '街角咖啡',
    lat: 31.2314,
    lng: 121.4737,
    category: '咖啡馆',
    dishes: <Dish>[Dish(name: '燕麦拿铁', verdict: 3)],
  ),
  Shop(
    id: 2,
    name: '不远的牛肉面',
    lat: 31.2424,
    lng: 121.4737,
    category: '面馆',
    dishes: <Dish>[Dish(name: '红烧牛肉面', verdict: 2)],
  ),
];

Future<void> _pumpMap(
  WidgetTester tester, {
  required MemoryShopStore store,
  required FakeMapProvider provider,
  required MemoryMapConsentStore consent,
  MemoryLocationCache? cache,
  Size size = const Size(900, 1600),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    FoodMapApp(
      store: store,
      mapProvider: provider,
      consentStore: consent,
      locationCache: cache,
    ),
  );
  await tester.pumpAndSettle();
}

Finder _nearby(int id) => find.byKey(ValueKey<String>('nearby-entry-$id'));

void main() {
  testWidgets('未同意不建图不定位；拒绝后留在首屏地图的空位，全部仍可看，重新同意才启动', (tester) async {
    final provider = FakeMapProvider();
    final consent = MemoryMapConsentStore();
    final store = MemoryShopStore(_seedShops());
    await _pumpMap(tester, store: store, provider: provider, consent: consent);

    expect(find.text('地图要先说清一件事'), findsOneWidget);
    expect(provider.prepareCalls, 0);
    expect(provider.buildMapCalls, 0);
    expect(provider.locateCalls, 0);
    expect(find.text('今天，馋哪一口？'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('map-consent-deny')));
    await tester.pumpAndSettle();
    expect(consent.value, isFalse);
    expect(provider.prepareCalls, 0);
    expect(provider.buildMapCalls, 0);
    expect(provider.locateCalls, 0);
    expect(find.text('地图先没开'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('nav-add')), findsOneWidget);

    // 列表还在，只是不在首屏了。
    await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
    await tester.pumpAndSettle();
    expect(find.text('我的馋单'), findsOneWidget);
    expect(find.text('巷口牛肉面'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('nav-map')));
    await tester.pumpAndSettle();
    expect(find.text('地图先没开'), findsOneWidget);
    expect(provider.buildMapCalls, 0);

    await tester.tap(find.byKey(const ValueKey<String>('map-open-consent')));
    await tester.pumpAndSettle();
    expect(find.text('地图要先说清一件事'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('map-consent-allow')));
    await tester.pumpAndSettle();

    expect(consent.value, isTrue);
    expect(provider.prepareCalls, 1);
    expect(provider.buildMapCalls, greaterThanOrEqualTo(1));
    expect(provider.locateCalls, 1);
    expect(provider.prepared, isTrue);
    expect(find.text('今天，馋哪一口？'), findsOneWidget);
    expect(find.text('1 家记过的店 · 点标记看店卡'), findsOneWidget);
    expect(
      provider.lastPins.map((pin) => pin.shopId),
      containsAll(<int>[1, -1]),
    );
    expect(provider.lastPins.map((pin) => pin.shopId), isNot(contains(2)));
  });

  testWidgets('存过同意就直接进地图；自动定位打点，标记和附近条目都能开店卡并编辑回写', (tester) async {
    final provider = FakeMapProvider();
    final store = MemoryShopStore(_seedShops());
    await _pumpMap(
      tester,
      store: store,
      provider: provider,
      consent: MemoryMapConsentStore(true),
    );

    expect(find.text('地图要先说清一件事'), findsNothing);
    expect(find.text('今天，馋哪一口？'), findsOneWidget);
    expect(provider.prepareCalls, 1);
    expect(provider.locateCalls, 1);
    expect(provider.frameCalls, 1);
    expect(provider.framedFallback, provider.location);
    expect(
      provider.framedPins!.singleWhere((pin) => pin.shopId == -1).position,
      provider.location,
    );
    expect(
      provider.lastPins.where((pin) => pin.shopId >= 0).map((pin) => pin.title),
      <String>['巷口牛肉面'],
    );
    expect(provider.lastPins.where((pin) => pin.shopId == -1), hasLength(1));
    expect(find.text('1 家记过的店 · 点标记看店卡'), findsOneWidget);
    expect(
      find.text(formatDistance(distanceMeters(_origin, _origin))),
      findsOneWidget,
    );

    // 真标记（替身里的可点按钮）打开完整店卡。
    await tester.tap(find.byKey(const ValueKey<String>('fake-pin-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('edit-shop-1')), findsOneWidget);
    expect(find.text('和平路 12 号'), findsOneWidget);
    expect(find.text('红烧牛肉面'), findsOneWidget);
    expect(find.text('周末要排队。'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('edit-shop-1')), findsNothing);

    // 地图下面小半的附近条目也进同一张店卡，再从店卡进编辑。
    await tester.tap(_nearby(1));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('edit-shop-1')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('edit-shop-1')));
    await tester.pumpAndSettle();
    expect(find.text('改一改这家店'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-name-field')),
      '巷口牛肉面·新店',
    );
    await tester.tap(find.byKey(const ValueKey<String>('save-shop-button')));
    await tester.pumpAndSettle();

    expect(store.snapshot.first.name, '巷口牛肉面·新店');
    expect(find.text('改好了。'), findsOneWidget);
    // 地图标记和附近条目各显示一次。
    expect(find.text('巷口牛肉面·新店'), findsNWidgets(2));
    expect(
      provider.lastPins.where((pin) => pin.shopId == 1).single.title,
      '巷口牛肉面·新店',
    );
  });

  testWidgets('地图占一多半，附近按由近到远排、不设半径，没坐标的店不混进去', (tester) async {
    final provider = FakeMapProvider()..location = _origin;
    final store = MemoryShopStore(_nearbyShops());
    await _pumpMap(
      tester,
      store: store,
      provider: provider,
      consent: MemoryMapConsentStore(true),
      size: const Size(900, 1800),
    );

    final mapSize = tester.getSize(
      find.byKey(const ValueKey<String>('map-stage')),
    );
    final panelSize = tester.getSize(
      find.byKey(const ValueKey<String>('nearby-panel')),
    );
    final ratio = mapSize.height / (mapSize.height + panelSize.height);
    expect(ratio, closeTo(0.64, 0.01));
    expect(mapSize.height, greaterThan(panelSize.height));
    expect(
      tester.getTopLeft(_nearby(1)).dy,
      lessThan(tester.getTopLeft(_nearby(2)).dy),
    );
    expect(
      tester.getTopLeft(_nearby(2)).dy,
      lessThan(tester.getTopLeft(_nearby(3)).dy),
    );

    expect(_nearby(4), findsNothing);
    expect(_nearby(1), findsOneWidget);
    expect(_nearby(2), findsOneWidget);
    expect(_nearby(3), findsOneWidget);
    expect(
      find.descendant(of: _nearby(1), matching: find.text('街角咖啡')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _nearby(2), matching: find.text('不远的牛肉面')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _nearby(3), matching: find.text('远一点的烧烤')),
      findsOneWidget,
    );
    expect(find.text('没定位的豆花店'), findsNothing);
    expect(find.text('3 家'), findsOneWidget);
    expect(find.text('3 家记过的店 · 点标记看店卡'), findsOneWidget);

    for (final target in <LatLng>[_near, _middle, _far]) {
      expect(
        find.text(formatDistance(distanceMeters(_origin, target))),
        findsOneWidget,
      );
    }
    final pins = provider.lastPins.map((pin) => pin.shopId).toList();
    expect(pins.where((id) => id >= 0), containsAll(<int>[1, 2, 3]));
    expect(pins, isNot(contains(4)));
    expect(pins, contains(-1));
  });

  testWidgets('定位失败不塞假位置，显示原话可重试；重试成功后才落我的位置', (tester) async {
    final provider = FakeMapProvider()
      ..locateError = const MapException('没拿到定位权限。允许定位后再点一次。');
    final cache = MemoryLocationCache();
    final store = MemoryShopStore(_nearbyShops());
    await _pumpMap(
      tester,
      store: store,
      provider: provider,
      consent: MemoryMapConsentStore(true),
      cache: cache,
      size: const Size(900, 1400),
    );

    expect(provider.locateCalls, 1);
    expect(find.text('没拿到定位权限。允许定位后再点一次。'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('nearby-retry-locate-button')),
      findsOneWidget,
    );
    expect(find.text('再定一次'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('fake-pin--1')), findsNothing);
    expect(_nearby(1), findsNothing);
    expect(_nearby(2), findsNothing);
    expect(find.text('先定个位'), findsOneWidget);
    expect(cache.value, isNull);
    expect(provider.frameCalls, 0);
    expect(provider.framedPins, isNull);

    provider.locateError = null;
    await tester.tap(
      find.byKey(const ValueKey<String>('nearby-retry-locate-button')),
    );
    await tester.pumpAndSettle();
    expect(provider.locateCalls, 2);
    expect(provider.frameCalls, 1);
    expect(provider.framedFallback, provider.location);
    expect(
      provider.framedPins!.singleWhere((pin) => pin.shopId == -1).position,
      provider.location,
    );
    expect(cache.value, provider.location);
    expect(find.byKey(const ValueKey<String>('fake-pin--1')), findsOneWidget);
    expect(find.text('没拿到定位权限。允许定位后再点一次。'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('nearby-retry-locate-button')),
      findsNothing,
    );
    expect(_nearby(1), findsOneWidget);
    expect(_nearby(2), findsOneWidget);
    expect(_nearby(3), findsOneWidget);
  });

  testWidgets('定位失败但有过上次位置：先按缓存排并标明，刷新成功后换成最新位置', (tester) async {
    const fresh = LatLng(31.238, 121.481);
    const failure = '没拿到定位权限。允许定位后再点一次。';
    final provider = FakeMapProvider()
      ..location = fresh
      ..locateError = const MapException(failure);
    final cache = MemoryLocationCache(_origin);
    final store = MemoryShopStore(_nearbyShops());
    await _pumpMap(
      tester,
      store: store,
      provider: provider,
      consent: MemoryMapConsentStore(true),
      cache: cache,
      size: const Size(900, 1800),
    );

    expect(provider.locateCalls, 1);
    expect(cache.value, _origin, reason: '缓存是上次真实定位，失败时不改写。');
    expect(
      find.byKey(const ValueKey<String>('nearby-location-notice')),
      findsOneWidget,
    );
    expect(find.text('$failure 先用上次的位置排。'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('fake-pin--1')), findsNothing);
    expect(
      tester.getTopLeft(_nearby(1)).dy,
      lessThan(tester.getTopLeft(_nearby(2)).dy),
    );
    expect(
      tester.getTopLeft(_nearby(2)).dy,
      lessThan(tester.getTopLeft(_nearby(3)).dy),
    );
    expect(
      find.byKey(const ValueKey<String>('nearby-refresh-button')),
      findsOneWidget,
    );

    provider.locateError = null;
    await tester.tap(
      find.byKey(const ValueKey<String>('nearby-refresh-button')),
    );
    await tester.pumpAndSettle();
    expect(provider.locateCalls, 2);
    expect(cache.value, fresh);
    expect(provider.frameCalls, 1);
    expect(provider.framedFallback, fresh);
    expect(
      provider.framedPins!.singleWhere((pin) => pin.shopId == -1).position,
      fresh,
    );
    expect(
      find.byKey(const ValueKey<String>('nearby-location-notice')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey<String>('fake-pin--1')), findsOneWidget);
    expect(
      tester.getTopLeft(_nearby(2)).dy,
      lessThan(tester.getTopLeft(_nearby(1)).dy),
    );
    expect(
      tester.getTopLeft(_nearby(1)).dy,
      lessThan(tester.getTopLeft(_nearby(3)).dy),
    );
  });

  testWidgets('没配地图时首屏给出说明，不碰地图实现', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(FoodMapApp(store: MemoryShopStore(_seedShops())));
    await tester.pumpAndSettle();
    expect(find.text('地图还没配 Key'), findsOneWidget);
    expect(find.text('地图要先说清一件事'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('locate-me-button')),
      findsNothing,
    );
  });
}
