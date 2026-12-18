import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:food_map/app.dart';

import 'support/fakes.dart';

Future<void> _pumpApp(WidgetTester tester, MemoryShopStore store) async {
  await tester.binding.setSurfaceSize(const Size(900, 1500));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(FoodMapApp(store: store));
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _optionIn(String pickerKey, String label) {
  return find.descendant(
    of: find.byKey(ValueKey<String>(pickerKey)),
    matching: find.text(label),
  );
}

void main() {
  testWidgets('首屏是地图，底栏只有地图、中间加号、全部；全部里才有空状态和录入入口', (tester) async {
    final store = MemoryShopStore();
    await _pumpApp(tester, store);

    expect(find.text('地图还没配 Key'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('nav-map')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('nav-add')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('nav-all')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('tab-nearby')), findsNothing);
    expect(find.byKey(const ValueKey<String>('tab-map')), findsNothing);
    expect(find.byKey(const ValueKey<String>('add-shop-fab')), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('empty-add-button')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
    await tester.pumpAndSettle();
    expect(find.text('我的馋单'), findsOneWidget);
    expect(find.text('还没记下第一口馋'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('empty-add-button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('shop-filter-panel')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey<String>('empty-add-button')));
    await tester.pumpAndSettle();
    // 新记录页标题和底部保存按钮都用这一句。
    expect(find.text('记下这口馋'), findsNWidgets(2));
    expect(
      find.byKey(const ValueKey<String>('shop-name-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('dish-name-field-0')),
      findsOneWidget,
    );
  });

  testWidgets('底栏中间加号从地图首屏直接打开录入，存完留在原页，全部里能读到', (tester) async {
    final store = MemoryShopStore();
    await _pumpApp(tester, store);

    await tester.tap(find.byKey(const ValueKey<String>('nav-add')));
    await tester.pumpAndSettle();
    expect(find.text('记下这口馋'), findsNWidgets(2));
    expect(
      find.byKey(const ValueKey<String>('shop-name-field')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-name-field')),
      '  巷口牛肉面  ',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('dish-name-field-0')),
      '红烧牛肉面',
    );
    await tester.tap(find.byKey(const ValueKey<String>('save-shop-button')));
    await tester.pumpAndSettle();

    expect(store.snapshot, hasLength(1));
    expect(store.snapshot.single.name, '巷口牛肉面');
    expect(find.text('记下了。'), findsOneWidget);
    // 还在地图首屏；没有地图配置所以仍是说明卡，而不是被切去列表。
    expect(find.text('地图还没配 Key'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
    await tester.pumpAndSettle();
    expect(find.text('吃过的 1 家店，都收在这儿。'), findsOneWidget);
    expect(find.text('巷口牛肉面'), findsOneWidget);
    expect(find.text('红烧牛肉面'), findsOneWidget);
  });

  testWidgets('空表单不落库，必填项给出提示', (tester) async {
    final store = MemoryShopStore();
    await _pumpApp(tester, store);
    await tester.tap(find.byKey(const ValueKey<String>('nav-add')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('save-shop-button')));
    await tester.pumpAndSettle();

    expect(find.text('给这家店起个名字'), findsOneWidget);
    expect(find.text('这道菜叫什么？'), findsOneWidget);
    expect(store.snapshot, isEmpty);
    expect(find.text('记下这口馋'), findsNWidgets(2));
  });

  testWidgets('我的馋单里录入、展示、编辑、删除走完整条路', (tester) async {
    final store = MemoryShopStore();
    await _pumpApp(tester, store);
    await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('empty-add-button')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-name-field')),
      '  巷口牛肉面  ',
    );
    await tester.tap(find.byKey(const ValueKey<String>('shop-category-面馆')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-address-field')),
      '和平路 12 号',
    );
    await tester.tap(_optionIn('shop-verdict-picker', '对味'));
    await tester.pump();

    await tester.enterText(
      find.byKey(const ValueKey<String>('dish-name-field-0')),
      '红烧牛肉面',
    );
    await _tapVisible(tester, _optionIn('dish-verdict-picker-0', '还馋'));
    await tester.enterText(
      find.byKey(const ValueKey<String>('dish-note-field-0')),
      '汤头很香，面偏软',
    );

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('add-dish-button')),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('dish-name-field-1')),
      '冰豆浆',
    );
    await _tapVisible(tester, _optionIn('dish-verdict-picker-1', '对味'));
    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-note-field')),
      '周末要排队，下次点微辣。',
    );

    await tester.tap(find.byKey(const ValueKey<String>('save-shop-button')));
    await tester.pumpAndSettle();

    expect(store.snapshot, hasLength(1));
    final saved = store.snapshot.single;
    expect(saved.id, 1);
    expect(saved.name, '巷口牛肉面');
    expect(saved.category, '面馆');
    expect(saved.address, '和平路 12 号');
    expect(saved.verdict, 2);
    expect(saved.note, '周末要排队，下次点微辣。');
    expect(saved.lat, isNull);
    expect(saved.lng, isNull);
    expect(saved.dishes, hasLength(2));
    expect(saved.dishes[0].name, '红烧牛肉面');
    expect(saved.dishes[0].verdict, 3);
    expect(saved.dishes[0].note, '汤头很香，面偏软');
    expect(saved.dishes[1].name, '冰豆浆');

    expect(find.text('吃过的 1 家店，都收在这儿。'), findsOneWidget);
    final card = find.byKey(const ValueKey<String>('shop-card-1'));
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.text(text));
    expect(inCard('巷口牛肉面'), findsOneWidget);
    expect(inCard('面馆'), findsOneWidget);
    expect(inCard('和平路 12 号'), findsOneWidget);
    expect(inCard('红烧牛肉面'), findsOneWidget);
    expect(inCard('冰豆浆'), findsOneWidget);
    expect(inCard('还馋'), findsOneWidget);
    expect(inCard('周末要排队，下次点微辣。'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('shop-filter-panel')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('add-shop-fab')), findsNothing);

    // 编辑：改店名、店铺评价、第一道菜，删掉第二道菜。
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('edit-shop-1')),
    );
    expect(find.text('改一改这家店'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-name-field')),
      '巷口牛肉面·新店',
    );
    await tester.tap(_optionIn('shop-verdict-picker', '还馋'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey<String>('dish-name-field-0')),
      '红烧牛肉面（大碗）',
    );
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('remove-dish-1')),
    );
    expect(
      find.byKey(const ValueKey<String>('dish-name-field-1')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey<String>('save-shop-button')));
    await tester.pumpAndSettle();

    expect(store.snapshot, hasLength(1));
    final edited = store.snapshot.single;
    expect(edited.id, 1);
    expect(edited.name, '巷口牛肉面·新店');
    expect(edited.verdict, 3);
    expect(edited.dishes, hasLength(1));
    expect(edited.dishes.single.name, '红烧牛肉面（大碗）');
    expect(find.text('巷口牛肉面·新店'), findsOneWidget);
    expect(find.text('红烧牛肉面（大碗）'), findsOneWidget);
    expect(find.text('冰豆浆'), findsNothing);

    // 删除：先点「留着」不该动，再确认才真删。
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('delete-shop-1')),
    );
    expect(find.text('这口馋不要了？'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('cancel-delete-button')),
    );
    await tester.pumpAndSettle();
    expect(store.snapshot, hasLength(1));
    expect(find.text('巷口牛肉面·新店'), findsOneWidget);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('delete-shop-1')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('confirm-delete-button')),
    );
    await tester.pumpAndSettle();
    expect(store.snapshot, isEmpty);
    expect(find.text('还没记下第一口馋'), findsOneWidget);
    expect(find.text('从最近吃的那顿开始，把店和馋的那一口都记下。'), findsOneWidget);
  });

  testWidgets('页面重建后从同一个库读回已存的店', (tester) async {
    final store = MemoryShopStore();
    await _pumpApp(tester, store);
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
    await tester.tap(find.byKey(const ValueKey<String>('save-shop-button')));
    await tester.pumpAndSettle();
    expect(store.snapshot, hasLength(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _pumpApp(tester, store);
    // 新打开还是地图首屏。
    expect(find.text('地图还没配 Key'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
    await tester.pumpAndSettle();
    expect(find.text('巷口牛肉面'), findsOneWidget);
    expect(find.text('红烧牛肉面'), findsOneWidget);
    expect(find.text('吃过的 1 家店，都收在这儿。'), findsOneWidget);
  });
}
