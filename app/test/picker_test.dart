import 'package:flutter_test/flutter_test.dart';
import 'package:food_map/core/location_cache.dart';
import 'package:food_map/core/theme.dart';
import 'package:food_map/core/map_consent_store.dart';
import 'package:food_map/app.dart';
import 'package:food_map/map/map_provider.dart';
import 'package:food_map/screens/map_picker_page.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';

const _initial = LatLng(31.2304, 121.4737);
const _shopLocation = LatLng(31.231, 121.474);

Future<Future<PickedPlace?>?> _openPicker(
  WidgetTester tester, {
  required FakeMapProvider provider,
  LatLng initial = _initial,
  String initialKeyword = '',
  LocationCache? cache,
}) async {
  Future<PickedPlace?>? result;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildWarmTheme(),
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => Center(
            child: ElevatedButton(
              key: const ValueKey<String>('open-picker-button'),
              onPressed: () {
                result = Navigator.of(context).push<PickedPlace>(
                  MaterialPageRoute<PickedPlace>(
                    builder: (_) => MapPickerPage(
                      provider: provider,
                      initial: initial,
                      initialKeyword: initialKeyword,
                      locationCache: cache,
                    ),
                  ),
                );
              },
              child: const Text('去选点'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const ValueKey<String>('open-picker-button')));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('搜店名要等停顿再查，点候选后带回坐标、店名和地址', (tester) async {
    final provider = FakeMapProvider()
      ..searchResults = const <PlaceCandidate>[
        PlaceCandidate(
          name: '巷口牛肉面',
          location: _shopLocation,
          address: '黄浦区和平路 12 号',
        ),
        PlaceCandidate(name: '巷口牛肉面（分店）', location: LatLng(31.232, 121.474)),
      ];
    final result = await _openPicker(tester, provider: provider);
    expect(provider.searchCalls, 0);

    await tester.enterText(
      find.byKey(const ValueKey<String>('place-search-field')),
      '牛肉面',
    );
    await tester.pump(const Duration(milliseconds: 499));
    expect(provider.searchCalls, 0);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();

    expect(provider.searchCalls, 1);
    expect(provider.lastSearchKeyword, '牛肉面');
    expect(
      find.byKey(const ValueKey<String>('place-candidate-0')),
      findsOneWidget,
    );
    expect(find.text('黄浦区和平路 12 号'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('place-candidate-0')));
    await tester.pumpAndSettle();
    expect(provider.movedPickerTo, _shopLocation);
    expect(provider.movedPickerZoom, 17);
    expect(provider.movedTo, isNull);
    expect(
      find.byKey(const ValueKey<String>('place-candidate-0')),
      findsNothing,
    );
    final searchField = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('place-search-field')),
    );
    expect(searchField.controller?.text, '巷口牛肉面');
    expect(find.text('巷口牛肉面'), findsWidgets);
    expect(find.text('黄浦区和平路 12 号'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('confirm-picked-location-button')),
    );
    await tester.pumpAndSettle();
    final picked = await result;
    expect(picked, isNotNull);
    expect(picked!.location, _shopLocation);
    expect(picked.address, '黄浦区和平路 12 号');
    expect(picked.name, '巷口牛肉面');
    expect(provider.describeCalls, 0);
  });

  testWidgets('打开带初始店名会自动查一次，页面重建不重置选点中心', (tester) async {
    final provider = FakeMapProvider()
      ..searchResults = const <PlaceCandidate>[
        PlaceCandidate(
          name: '巷口牛肉面',
          location: _shopLocation,
          address: '黄浦区和平路 12 号',
        ),
      ];
    await _openPicker(tester, provider: provider, initialKeyword: '巷口牛肉面');
    expect(provider.searchCalls, 1);
    expect(provider.lastSearchKeyword, '巷口牛肉面');
    expect(
      find.byKey(const ValueKey<String>('place-candidate-0')),
      findsOneWidget,
    );
    expect(provider.buildPickerCalls, greaterThanOrEqualTo(1));
    expect(provider.movedPickerTo, isNull);
  });

  testWidgets('手动拖图后用逆地理编码补地址；认不出也不拦着选点', (tester) async {
    final provider = FakeMapProvider()
      ..dragTarget = const LatLng(31.235, 121.480)
      ..description = '黄浦区和平路 12 号';
    final result = await _openPicker(tester, provider: provider);

    await tester.tap(find.byKey(const ValueKey<String>('fake-picker-drag')));
    await tester.pumpAndSettle();
    expect(find.text('31.23500, 121.48000'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('confirm-picked-location-button')),
    );
    await tester.pumpAndSettle();
    final picked = await result;
    expect(picked, isNotNull);
    expect(picked!.location, const LatLng(31.235, 121.480));
    expect(picked.address, '黄浦区和平路 12 号');
    expect(picked.name, isNull);
    expect(provider.describeCalls, 1);
    expect(provider.describedLocation, const LatLng(31.235, 121.480));
    expect(provider.movedPickerTo, isNull);
  });

  testWidgets('逆地理编码失败时仍把准确坐标带回去，不编地址', (tester) async {
    final provider = FakeMapProvider()
      ..dragTarget = const LatLng(31.235, 121.480)
      ..describeError = const MapException('这次没认出地址');
    final result = await _openPicker(tester, provider: provider);
    await tester.tap(find.byKey(const ValueKey<String>('fake-picker-drag')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('confirm-picked-location-button')),
    );
    await tester.pumpAndSettle();
    final picked = await result;
    expect(picked, isNotNull);
    expect(picked!.location, const LatLng(31.235, 121.480));
    expect(picked.address, isNull);
    expect(provider.describeCalls, 1);
  });

  testWidgets('搜店失败保留原地图中心，仍能确认手拖的位置', (tester) async {
    final provider = FakeMapProvider()
      ..searchError = const MapException('店名没搜成，稍后再试。也可以直接拖地图选点。')
      ..dragTarget = const LatLng(31.236, 121.481);
    final result = await _openPicker(tester, provider: provider);
    await tester.enterText(
      find.byKey(const ValueKey<String>('place-search-field')),
      '不存在的店',
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(provider.searchCalls, 1);
    expect(find.text('店名没搜成，稍后再试。也可以直接拖地图选点。'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('fake-picker-drag')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('confirm-picked-location-button')),
    );
    await tester.pumpAndSettle();
    final picked = await result;
    expect(picked?.location, const LatLng(31.236, 121.481));
  });

  testWidgets('选点页的当前定位会移镜头、记上次位置，失败弹提示不改中心', (tester) async {
    final provider = FakeMapProvider()..location = const LatLng(31.22, 121.46);
    final cache = MemoryLocationCache();
    await _openPicker(tester, provider: provider, cache: cache);

    await tester.tap(
      find.byKey(const ValueKey<String>('picker-locate-button')),
    );
    await tester.pumpAndSettle();
    expect(provider.locateCalls, 1);
    expect(provider.movedPickerTo, provider.location);
    expect(cache.value, provider.location);
    expect(find.text('31.22000, 121.46000'), findsOneWidget);

    provider
      ..location = const LatLng(31.25, 121.49)
      ..movedPickerTo = null
      ..locateError = const MapException('没拿到定位权限。允许定位后再点一次。');
    await tester.tap(
      find.byKey(const ValueKey<String>('picker-locate-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('没拿到定位权限。允许定位后再点一次。'), findsOneWidget);
    expect(provider.movedPickerTo, isNull);
    expect(cache.value, const LatLng(31.22, 121.46));
    expect(find.text('31.22000, 121.46000'), findsOneWidget);
  });

  testWidgets('录入页选点后保存坐标和认出的地址；编辑时可以清掉位置', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = MemoryShopStore();
    final provider = FakeMapProvider()
      ..dragTarget = const LatLng(31.235, 121.480)
      ..description = '黄浦区和平路 12 号';
    await tester.pumpWidget(
      FoodMapApp(
        store: store,
        mapProvider: provider,
        consentStore: MemoryMapConsentStore(true),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('nav-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-name-field')),
      '巷口牛肉面',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('dish-name-field-0')),
      '红烧牛肉面',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('pick-location-button')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('pick-location-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('在地图上选位置'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('fake-picker-drag')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('confirm-picked-location-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('31.23500, 121.48000'), findsOneWidget);
    expect(find.text('黄浦区和平路 12 号'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('save-shop-button')));
    await tester.pumpAndSettle();
    final saved = store.snapshot.single;
    expect(saved.lat, 31.235);
    expect(saved.lng, 121.48);
    expect(saved.address, '黄浦区和平路 12 号');
    expect(saved.dishes.single.name, '红烧牛肉面');
    // 存完仍在地图首屏；切到全部记录里编辑。
    await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
    await tester.pumpAndSettle();
    expect(find.text('巷口牛肉面'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('edit-shop-1')), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('edit-shop-1')),
    );
    await tester.tap(find.byKey(const ValueKey<String>('edit-shop-1')));
    await tester.pumpAndSettle();
    expect(find.text('改一改这家店'), findsOneWidget);
    expect(find.text('31.23500, 121.48000'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('clear-location-button')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('clear-location-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('还没标位置'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('save-shop-button')));
    await tester.pumpAndSettle();
    final cleared = store.snapshot.single;
    expect(cleared.lat, isNull);
    expect(cleared.lng, isNull);
    expect(cleared.name, '巷口牛肉面');
    expect(cleared.dishes.single.name, '红烧牛肉面');
  });

  testWidgets('没同意地图隐私说明时，录入页不出现选点入口，也不碰地图服务', (tester) async {
    final store = MemoryShopStore();
    final provider = FakeMapProvider();
    await tester.pumpWidget(
      FoodMapApp(
        store: store,
        mapProvider: provider,
        consentStore: MemoryMapConsentStore(false),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('nav-add')));
    await tester.pumpAndSettle();
    expect(find.text('记下这口馋'), findsNWidgets(2));
    expect(
      find.byKey(const ValueKey<String>('pick-location-button')),
      findsNothing,
    );
    expect(provider.prepareCalls, 0);
    expect(provider.buildPickerCalls, 0);
    expect(provider.locateCalls, 0);
    expect(provider.searchCalls, 0);
  });
}
