import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:food_map/app.dart';
import 'package:food_map/data/dish_photo_store.dart';
import 'package:food_map/data/models.dart';

import 'support/fakes.dart';

const ValueKey<String> _pick0 = ValueKey<String>('dish-pick-photo-0');
const ValueKey<String> _preview0 = ValueKey<String>('dish-photo-preview-0');

String _key(String value) => 'shop-category-$value';

String _fixture(String name) => File('test/fixtures/$name').absolute.path;

/// 只替身「相册选图 + 落盘位置」这一步；真实复制、路径保护、删文件由 dish_photo_store_test 覆盖。
class _FakePhotoStore implements DishPhotoStore {
  final List<String> pickNames = <String>[];
  final List<String> tablePickNames = <String>[];
  final Map<String, String> files = <String, String>{};
  final List<String> deleted = <String>[];
  String? lastPicked;
  int _sequence = 0;

  void addExisting(String relativePath, String fixture) {
    files[relativePath] = _fixture(fixture);
  }

  @override
  Future<String?> pickFromGallery() async => _pick(pickNames, 'dish');

  @override
  Future<String?> pickTablePhotoFromGallery() async =>
      _pick(tablePickNames, 'table');

  Future<String?> _pick(List<String> queue, String prefix) async {
    if (queue.isEmpty) return null;
    final name = queue.removeAt(0);
    final relative = 'photos/${prefix}_${_sequence += 1}_$name';
    files[relative] = _fixture(name);
    lastPicked = relative;
    return relative;
  }

  @override
  String? localPath(String? relativePath) => files[relativePath];

  @override
  Future<void> delete(String relativePath) async {
    deleted.add(relativePath);
    files.remove(relativePath);
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

bool _selected(WidgetTester tester, String category) {
  return tester
      .widget<ChoiceChip>(find.byKey(ValueKey<String>(_key(category))))
      .selected;
}

void main() {
  late _FakePhotoStore photos;

  setUp(() {
    photos = _FakePhotoStore();
  });

  Future<void> pumpApp(WidgetTester tester, MemoryShopStore store) async {
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(FoodMapApp(store: store, photoStore: photos));
    await tester.pumpAndSettle();
  }

  testWidgets('新记录：分类只点预设、可取消重选；选图有预览，保存后落库并展示', (tester) async {
    final store = MemoryShopStore();
    await pumpApp(tester, store);
    await tester.tap(find.byKey(const ValueKey<String>('nav-add')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('shop-category-field')),
      findsOneWidget,
    );
    final categoryField = find.byKey(
      const ValueKey<String>('shop-category-field'),
    );
    expect(
      find.descendant(of: categoryField, matching: find.byType(EditableText)),
      findsNothing,
    );
    for (final preset in <String>['炒菜', '烧烤', '小吃', '面馆']) {
      expect(find.byKey(ValueKey<String>(_key(preset))), findsOneWidget);
    }
    expect(_selected(tester, '烧烤'), isFalse);

    await tester.tap(find.byKey(ValueKey<String>(_key('烧烤'))));
    await tester.pump();
    expect(_selected(tester, '烧烤'), isTrue);
    await tester.tap(find.byKey(ValueKey<String>(_key('小吃'))));
    await tester.pump();
    expect(_selected(tester, '小吃'), isTrue);
    expect(_selected(tester, '烧烤'), isFalse);
    await tester.tap(find.byKey(ValueKey<String>(_key('小吃'))));
    await tester.pump();
    expect(_selected(tester, '小吃'), isFalse);
    await tester.tap(find.byKey(ValueKey<String>(_key('烧烤'))));
    await tester.pump();
    expect(_selected(tester, '烧烤'), isTrue);

    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-name-field')),
      '老陈烧烤',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('dish-name-field-0')),
      '烤五花',
    );

    photos.pickNames.add('dish_a.png');
    expect(find.byKey(_preview0), findsNothing);
    await _tapVisible(tester, find.byKey(_pick0));
    expect(find.byKey(_preview0), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('dish-remove-photo-0')),
      findsOneWidget,
    );
    final picked = photos.lastPicked!;
    expect(photos.localPath(picked), _fixture('dish_a.png'));
    expect(store.snapshot, isEmpty);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('save-shop-button')),
    );
    expect(store.snapshot, hasLength(1));
    final saved = store.snapshot.single;
    expect(saved.name, '老陈烧烤');
    expect(saved.category, '烧烤');
    expect(saved.tablePhotoPath, isNull);
    expect(saved.dishes.single.photoPath, picked);
    expect(
      photos.localPath(saved.dishes.single.photoPath),
      _fixture('dish_a.png'),
    );
    expect(photos.deleted, isEmpty);

    await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey<String>('dish-photo-1-${saved.dishes.single.id}')),
      findsOneWidget,
    );
    expect(find.byKey(_preview0), findsNothing);
  });

  testWidgets('新记录可选同席照：选了才有预览，保存后随卡片展示', (tester) async {
    final store = MemoryShopStore();
    await pumpApp(tester, store);
    await tester.tap(find.byKey(const ValueKey<String>('nav-add')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('table-photo-field')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('table-photo-preview')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('table-photo-pick-button')),
      findsOneWidget,
    );
    expect(find.text('整顿饭留一张，选填；只存在这台手机里。'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-name-field')),
      '夜宵摊',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('dish-name-field-0')),
      '烤茄子',
    );
    photos.tablePickNames.add('dish_a.png');
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('table-photo-pick-button')),
    );

    final picked = photos.lastPicked!;
    expect(picked, startsWith('photos/table_'));
    expect(
      find.byKey(const ValueKey<String>('table-photo-preview')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('table-photo-remove-button')),
      findsOneWidget,
    );
    expect(store.snapshot, isEmpty);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('save-shop-button')),
    );
    final saved = store.snapshot.single;
    expect(saved.tablePhotoPath, picked);
    expect(saved.dishes.single.photoPath, isNull);
    expect(photos.deleted, isEmpty);

    await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey<String>('table-photo-${saved.id}')),
      findsOneWidget,
    );
    expect(find.text('同席照'), findsOneWidget);
  });

  testWidgets('编辑旧记录：同席照换图先留旧图，保存才清旧图；去掉后保存即清', (tester) async {
    const oldTable = 'photos/table_old.png';
    photos.addExisting(oldTable, 'dish_a.png');
    final store = MemoryShopStore(<Shop>[
      const Shop(
        id: 1,
        name: '巷口牛肉面',
        tablePhotoPath: oldTable,
        dishes: <Dish>[Dish(id: 1, name: '招牌面')],
      ),
    ]);
    await pumpApp(tester, store);
    await _tapVisible(tester, find.byKey(const ValueKey<String>('nav-all')));
    expect(find.byKey(const ValueKey<String>('table-photo-1')), findsOneWidget);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('edit-shop-1')),
    );
    expect(
      find.byKey(const ValueKey<String>('table-photo-preview')),
      findsOneWidget,
    );
    photos.tablePickNames.add('dish_b.png');
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('table-photo-pick-button')),
    );
    final replaced = photos.lastPicked!;
    expect(replaced, startsWith('photos/table_'));
    expect(photos.localPath(oldTable), isNotNull);
    expect(photos.deleted, isEmpty);
    expect(store.snapshot.single.tablePhotoPath, oldTable);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('save-shop-button')),
    );
    expect(store.snapshot.single.tablePhotoPath, replaced);
    expect(photos.localPath(oldTable), isNull);
    expect(photos.localPath(replaced), isNotNull);
    expect(photos.deleted, <String>[oldTable]);
    expect(find.byKey(const ValueKey<String>('table-photo-1')), findsOneWidget);
    expect(find.byKey(ValueKey<String>('dish-photo-1-1')), findsNothing);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('edit-shop-1')),
    );
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('table-photo-remove-button')),
    );
    expect(
      find.byKey(const ValueKey<String>('table-photo-preview')),
      findsNothing,
    );
    expect(photos.localPath(replaced), isNotNull);
    expect(photos.deleted, <String>[oldTable]);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('save-shop-button')),
    );
    expect(store.snapshot.single.tablePhotoPath, isNull);
    expect(photos.localPath(replaced), isNull);
    expect(photos.files, isEmpty);
    expect(photos.deleted, <String>[oldTable, replaced]);
    expect(find.byKey(const ValueKey<String>('table-photo-1')), findsNothing);
  });

  testWidgets('新记录里同席照换图、去掉或退出不保存，草稿文件都清掉', (tester) async {
    final store = MemoryShopStore();
    await pumpApp(tester, store);
    await tester.tap(find.byKey(const ValueKey<String>('nav-add')));
    await tester.pumpAndSettle();
    photos.tablePickNames.addAll(<String>['dish_a.png', 'dish_b.png']);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('table-photo-pick-button')),
    );
    final first = photos.lastPicked!;
    expect(
      find.byKey(const ValueKey<String>('table-photo-preview')),
      findsOneWidget,
    );
    expect(photos.files, hasLength(1));

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('table-photo-pick-button')),
    );
    final second = photos.lastPicked!;
    expect(second, isNot(first));
    expect(photos.localPath(first), isNull);
    expect(photos.localPath(second), isNotNull);
    expect(photos.files, hasLength(1));
    expect(photos.deleted, <String>[first]);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('table-photo-remove-button')),
    );
    expect(
      find.byKey(const ValueKey<String>('table-photo-preview')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('table-photo-pick-button')),
      findsOneWidget,
    );
    expect(photos.localPath(second), isNull);
    expect(photos.files, isEmpty);
    expect(photos.deleted, <String>[first, second]);

    photos.tablePickNames.add('dish_a.png');
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('table-photo-pick-button')),
    );
    final third = photos.lastPicked!;
    expect(third, isNot(first));
    expect(photos.files, hasLength(1));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('地图还没配 Key'), findsOneWidget);
    expect(photos.localPath(third), isNull);
    expect(photos.files, isEmpty);
    expect(photos.deleted, <String>[first, second, third]);
    expect(store.snapshot, isEmpty);
  });

  testWidgets('旧记录的自由分类不丢：能原样保留，也能改成预设，旧选项不和新选项混选', (tester) async {
    final store = MemoryShopStore(<Shop>[
      const Shop(
        id: 1,
        name: '巷口小馆',
        category: '粤菜',
        dishes: <Dish>[Dish(id: 1, name: '白切鸡')],
      ),
    ]);
    await pumpApp(tester, store);
    await _tapVisible(tester, find.byKey(const ValueKey<String>('nav-all')));
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('edit-shop-1')),
    );

    final legacy = find.byKey(const ValueKey<String>('shop-category-legacy'));
    expect(legacy, findsOneWidget);
    expect(find.text('粤菜（原记录）'), findsOneWidget);
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('save-shop-button')),
    );
    expect(store.snapshot.single.category, '粤菜');

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('edit-shop-1')),
    );
    expect(
      find.byKey(const ValueKey<String>('shop-category-legacy')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(ValueKey<String>(_key('炒菜'))));
    await tester.pump();
    expect(_selected(tester, '炒菜'), isTrue);
    expect(
      find.byKey(const ValueKey<String>('shop-category-legacy')),
      findsNothing,
    );
    await tester.tap(find.byKey(ValueKey<String>(_key('烧烤'))));
    await tester.pump();
    expect(_selected(tester, '炒菜'), isFalse);
    expect(_selected(tester, '烧烤'), isTrue);
    await tester.tap(find.byKey(ValueKey<String>(_key('炒菜'))));
    await tester.pump();
    expect(_selected(tester, '炒菜'), isTrue);
    expect(_selected(tester, '烧烤'), isFalse);
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('save-shop-button')),
    );
    expect(store.snapshot.single.category, '炒菜');
  });

  testWidgets('编辑旧记录：换图先保留旧图，保存后才清旧图；去掉图保存后清空并删图', (tester) async {
    const oldPath = 'photos/old_dish.png';
    photos.addExisting(oldPath, 'dish_a.png');
    final store = MemoryShopStore(<Shop>[
      const Shop(
        id: 1,
        name: '巷口牛肉面',
        dishes: <Dish>[Dish(id: 1, name: '招牌面', photoPath: oldPath)],
      ),
    ]);
    await pumpApp(tester, store);
    await _tapVisible(tester, find.byKey(const ValueKey<String>('nav-all')));
    expect(
      find.byKey(const ValueKey<String>('dish-photo-1-1')),
      findsOneWidget,
    );

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('edit-shop-1')),
    );
    expect(find.byKey(_preview0), findsOneWidget);
    photos.pickNames.add('dish_b.png');
    await _tapVisible(tester, find.byKey(_pick0));
    expect(find.byKey(_preview0), findsOneWidget);
    final replacedPath = photos.lastPicked!;
    expect(photos.localPath(oldPath), isNotNull);
    expect(photos.localPath(replacedPath), _fixture('dish_b.png'));
    expect(photos.deleted, isEmpty);
    expect(store.snapshot.single.dishes.single.photoPath, oldPath);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('save-shop-button')),
    );
    expect(store.snapshot.single.dishes.single.photoPath, replacedPath);
    expect(photos.localPath(replacedPath), isNotNull);
    expect(photos.localPath(oldPath), isNull);
    expect(photos.deleted, <String>[oldPath]);
    expect(
      find.byKey(const ValueKey<String>('dish-photo-1-1')),
      findsOneWidget,
    );

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('edit-shop-1')),
    );
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('dish-remove-photo-0')),
    );
    expect(find.byKey(_preview0), findsNothing);
    expect(find.byKey(_pick0), findsOneWidget);
    expect(photos.localPath(replacedPath), isNotNull);

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('save-shop-button')),
    );
    expect(store.snapshot.single.dishes.single.photoPath, isNull);
    expect(photos.localPath(replacedPath), isNull);
    expect(photos.files, isEmpty);
    expect(photos.deleted, <String>[oldPath, replacedPath]);
    expect(find.byKey(const ValueKey<String>('dish-photo-1-1')), findsNothing);
  });

  testWidgets('新记录里选图后去掉或退出不保存，草稿图都清掉，库里不留东西', (tester) async {
    final store = MemoryShopStore();
    await pumpApp(tester, store);
    await tester.tap(find.byKey(const ValueKey<String>('nav-add')));
    await tester.pumpAndSettle();
    photos.pickNames.addAll(<String>['dish_a.png', 'dish_b.png']);

    await _tapVisible(tester, find.byKey(_pick0));
    expect(find.byKey(_preview0), findsOneWidget);
    final first = photos.lastPicked!;
    expect(photos.files, hasLength(1));

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('dish-remove-photo-0')),
    );
    expect(find.byKey(_preview0), findsNothing);
    expect(photos.localPath(first), isNull);
    expect(photos.deleted, <String>[first]);

    await _tapVisible(tester, find.byKey(_pick0));
    final second = photos.lastPicked!;
    expect(second, isNot(first));
    expect(photos.files, hasLength(1));
    expect(store.snapshot, isEmpty);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('地图还没配 Key'), findsOneWidget);
    expect(photos.localPath(second), isNull);
    expect(photos.files, isEmpty);
    expect(photos.deleted, <String>[first, second]);
    expect(store.snapshot, isEmpty);
  });

  testWidgets('删掉带图与同席照的店，落盘照片一起清掉；未确认前先不删', (tester) async {
    const oldPath = 'photos/old_dish.png';
    const oldTable = 'photos/table_old.png';
    photos.addExisting(oldPath, 'dish_a.png');
    photos.addExisting(oldTable, 'dish_b.png');
    final store = MemoryShopStore(<Shop>[
      const Shop(
        id: 1,
        name: '巷口牛肉面',
        tablePhotoPath: oldTable,
        dishes: <Dish>[Dish(id: 1, name: '招牌面', photoPath: oldPath)],
      ),
    ]);
    await pumpApp(tester, store);
    await _tapVisible(tester, find.byKey(const ValueKey<String>('nav-all')));

    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('delete-shop-1')),
    );
    expect(photos.localPath(oldPath), isNotNull);
    expect(photos.localPath(oldTable), isNotNull);
    await _tapVisible(
      tester,
      find.byKey(const ValueKey<String>('confirm-delete-button')),
    );
    expect(store.snapshot, isEmpty);
    expect(photos.localPath(oldPath), isNull);
    expect(photos.localPath(oldTable), isNull);
    expect(photos.files, isEmpty);
    expect(photos.deleted, <String>[oldPath, oldTable]);
    expect(find.text('还没记下第一口馋'), findsOneWidget);
  });
}
