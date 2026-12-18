import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_map/core/amap_key_store.dart';
import 'package:food_map/core/map_consent_store.dart';
import 'package:food_map/core/theme.dart';
import 'package:food_map/onboarding_gate.dart';
import 'package:food_map/screens/onboarding_page.dart';

import 'support/fakes.dart';

/// 明显是测试用的假 Key，只验证形状与存取，不是真的高德凭据。
const _dummyKey = '0123456789abcdef0123456789abcdef';
const _fieldKey = ValueKey<String>('onboarding-amap-key-field');
const _saveKey = ValueKey<String>('onboarding-amap-key-save');

Future<void> _useTallSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(900, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Future<void> _pumpOnboarding(
  WidgetTester tester,
  Future<void> Function(String key) onSubmit,
) async {
  await _useTallSurface(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildWarmTheme(),
      home: OnboardingPage(onSubmit: onSubmit),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('高德 Key 本机存储', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('没存过是空；存一次去掉首尾空白，重新读还在', () async {
      final store = SharedPreferencesAmapKeyStore();
      expect(await store.readKey(), isNull);

      await store.saveKey('  $_dummyKey\n');
      expect(await SharedPreferencesAmapKeyStore().readKey(), _dummyKey);
    });

    test('形状检查只认 32 位十六进制，不把五号字当 Key', () {
      expect(looksLikeAmapAndroidKey(_dummyKey), isTrue);
      expect(looksLikeAmapAndroidKey('  $_dummyKey\n'), isTrue);
      expect(looksLikeAmapAndroidKey(_dummyKey.toUpperCase()), isTrue);
      expect(looksLikeAmapAndroidKey(''), isFalse);
      expect(looksLikeAmapAndroidKey('0123456789abcdef'), isFalse);
      expect(looksLikeAmapAndroidKey('${_dummyKey}0'), isFalse);
      expect(looksLikeAmapAndroidKey('z' * 32), isFalse);
      expect(
        looksLikeAmapAndroidKey(
          '$_dummyKey '
          'x',
        ),
        isFalse,
      );
      expect(normalizeAmapKey('  $_dummyKey  '), _dummyKey);
    });
  });

  group('首次引导页', () {
    testWidgets('先亮完整品牌 slogan，再要 Key；空的、形状不对的都不放行', (tester) async {
      final submitted = <String>[];
      await _pumpOnboarding(tester, (String key) async {
        submitted.add(key);
      });

      expect(find.text('馋'), findsOneWidget);
      expect(find.text('馋有回甘　席有余人'), findsOneWidget);
      expect(find.text('馋有回甘'), findsNothing);
      expect(find.text('只记自己吃过的店，和当时那口馋。'), findsOneWidget);
      expect(find.text('配好你的高德 Key'), findsOneWidget);
      expect(find.byKey(_saveKey), findsOneWidget);
      // 没有任何跳过、稍后再说或先逛逛的入口。
      expect(find.textContaining('跳过'), findsNothing);
      expect(find.textContaining('稍后'), findsNothing);
      expect(find.textContaining('先逛逛'), findsNothing);

      await tester.tap(find.byKey(_saveKey));
      await tester.pump();
      expect(submitted, isEmpty);
      expect(find.text('还差一把 Key，填上才能开吃。'), findsOneWidget);

      await tester.enterText(find.byKey(_fieldKey), '12345');
      await tester.pump();
      expect(find.text('还差一把 Key，填上才能开吃。'), findsNothing);

      await tester.tap(find.byKey(_saveKey));
      await tester.pump();
      expect(submitted, isEmpty);
      expect(find.text('这把 Key 的形状不对：应是 32 位字母或数字，再核对一下。'), findsOneWidget);

      await tester.enterText(find.byKey(_fieldKey), 'z' * 32);
      await tester.pump();
      await tester.tap(find.byKey(_saveKey));
      await tester.pump();
      expect(submitted, isEmpty);
      expect(find.text('这把 Key 的形状不对：应是 32 位字母或数字，再核对一下。'), findsOneWidget);

      await tester.enterText(find.byKey(_fieldKey), '  $_dummyKey  ');
      await tester.pump();
      await tester.tap(find.byKey(_saveKey));
      await tester.pump();
      expect(submitted, <String>[_dummyKey]);
    });

    testWidgets('Key 默认遮着，眼睛能看能收；申请步骤能展开也能收起', (tester) async {
      await _pumpOnboarding(tester, (_) async {});

      TextField field() => tester.widget<TextField>(find.byKey(_fieldKey));
      expect(field().obscureText, isTrue);
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding-key-visibility')),
      );
      await tester.pump();
      expect(field().obscureText, isFalse);
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding-key-visibility')),
      );
      await tester.pump();
      expect(field().obscureText, isTrue);

      expect(
        find.byKey(const ValueKey<String>('onboarding-key-help')),
        findsNothing,
      );
      expect(find.textContaining('SHA1'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding-key-help-toggle')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('onboarding-key-help')),
        findsOneWidget,
      );
      expect(find.textContaining('lbs.amap.com'), findsOneWidget);
      expect(find.textContaining('服务平台选「Android 平台」'), findsOneWidget);
      expect(find.textContaining('com.linwan.food_map'), findsOneWidget);
      expect(find.textContaining('SHA1'), findsOneWidget);
      expect(find.textContaining('Web 服务 Key'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding-key-help-toggle')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('onboarding-key-help')),
        findsNothing,
      );
      expect(find.text('还没有 Key？点这里看怎么拿'), findsOneWidget);
    });

    testWidgets('存失败留在原地说明白，不把异常原文甩出来；再点能重试', (tester) async {
      var attempts = 0;
      String? accepted;
      await _pumpOnboarding(tester, (String key) async {
        attempts++;
        if (attempts == 1) throw StateError('disk full');
        accepted = key;
      });

      await tester.enterText(find.byKey(_fieldKey), _dummyKey);
      await tester.pump();
      await tester.tap(find.byKey(_saveKey));
      await tester.pumpAndSettle();
      expect(attempts, 1);
      expect(accepted, isNull);
      expect(find.text('没能存到本机，再点一次试试。'), findsOneWidget);
      expect(find.textContaining('disk full'), findsNothing);
      expect(find.text('配好了，开吃'), findsOneWidget);

      await tester.tap(find.byKey(_saveKey));
      await tester.pump();
      expect(attempts, 2);
      expect(accepted, _dummyKey);
    });
  });

  group('启动分流', () {
    testWidgets('没存过 Key 停在引导页、不建地图；填好进主界面后，隐私同意仍单独问', (tester) async {
      await _useTallSurface(tester);
      final provider = FakeMapProvider();
      final created = <String>[];
      final keys = MemoryAmapKeyStore();
      final consent = MemoryMapConsentStore();
      await tester.pumpWidget(
        AmapOnboardingGate(
          store: MemoryShopStore(),
          keyStore: keys,
          createMapProvider: (String key) {
            created.add(key);
            return provider;
          },
          consentStore: consent,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('馋有回甘　席有余人'), findsOneWidget);
      expect(find.byKey(_fieldKey), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('nav-map')), findsNothing);
      expect(created, isEmpty);
      expect(provider.prepareCalls, 0);

      await tester.enterText(find.byKey(_fieldKey), '  $_dummyKey  ');
      await tester.tap(find.byKey(_saveKey));
      await tester.pumpAndSettle();

      expect(keys.value, _dummyKey);
      expect(created, <String>[_dummyKey]);
      expect(find.byKey(_fieldKey), findsNothing);
      expect(find.text('馋有回甘　席有余人'), findsNothing);
      expect(find.text('地图要先说清一件事'), findsOneWidget);
      expect(provider.prepareCalls, 0);
      expect(provider.buildMapCalls, 0);
      expect(provider.locateCalls, 0);

      await tester.tap(find.byKey(const ValueKey<String>('map-consent-allow')));
      await tester.pumpAndSettle();
      expect(consent.value, isTrue);
      expect(provider.prepareCalls, 1);
      expect(provider.buildMapCalls, greaterThanOrEqualTo(1));
      expect(find.text('今天，馋哪一口？'), findsOneWidget);
    });

    testWidgets('存过合法 Key 就直接进主界面，引导页不再露面', (tester) async {
      await _useTallSurface(tester);
      final provider = FakeMapProvider();
      final created = <String>[];
      await tester.pumpWidget(
        AmapOnboardingGate(
          store: MemoryShopStore(),
          keyStore: MemoryAmapKeyStore('  $_dummyKey  '),
          createMapProvider: (String key) {
            created.add(key);
            return provider;
          },
          consentStore: MemoryMapConsentStore(true),
        ),
      );
      await tester.pumpAndSettle();

      expect(created, <String>[_dummyKey]);
      expect(find.byKey(_fieldKey), findsNothing);
      expect(find.text('馋有回甘　席有余人'), findsNothing);
      expect(find.text('今天，馋哪一口？'), findsOneWidget);
      expect(provider.prepareCalls, 1);
      expect(provider.buildMapCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('本机记录的 Key 形状不对时回到引导页，不拿坏值去建地图', (tester) async {
      await _useTallSurface(tester);
      final created = <String>[];
      await tester.pumpWidget(
        AmapOnboardingGate(
          store: MemoryShopStore(),
          keyStore: MemoryAmapKeyStore('not-a-key'),
          createMapProvider: (String key) {
            created.add(key);
            return FakeMapProvider();
          },
          consentStore: MemoryMapConsentStore(true),
        ),
      );
      await tester.pumpAndSettle();

      expect(created, isEmpty);
      expect(find.text('馋有回甘　席有余人'), findsOneWidget);
      expect(find.byKey(_fieldKey), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('nav-map')), findsNothing);
    });
  });
}
