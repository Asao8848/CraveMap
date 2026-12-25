import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/geo.dart';
import '../core/location_cache.dart';
import '../core/shop_categories.dart';
import '../core/theme.dart';
import '../data/dish_photo_store.dart';
import '../data/models.dart';
import '../data/shop_repository.dart';
import '../map/map_provider.dart';
import '../widgets/verdict_widgets.dart';
import 'map_picker_page.dart';

class ShopFormPage extends StatefulWidget {
  const ShopFormPage({
    super.key,
    required this.store,
    this.initial,
    this.mapProvider,
    this.locationCache,
    this.photoStore,
  });

  final ShopStore store;
  final Shop? initial;
  final MapProvider? mapProvider;
  final LocationCache? locationCache;
  final DishPhotoStore? photoStore;

  @override
  State<ShopFormPage> createState() => _ShopFormPageState();
}

class _ShopFormPageState extends State<ShopFormPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _addressController;
  late final TextEditingController _noteController;
  final TextEditingController _companionController = TextEditingController();
  final List<String> _companions = <String>[];
  final List<_DishDraft> _dishes = <_DishDraft>[];
  final List<_DishDraft> _retiredDishes = <_DishDraft>[];
  final Set<String> _stagedPhotos = <String>{};
  String? _category;
  int? _verdict;
  LatLng? _location;
  String? _tablePhotoPath;
  bool _pickingTablePhoto = false;
  bool _saving = false;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _nameController = TextEditingController(text: initial?.name ?? '');
    final savedCategory = initial?.category?.trim();
    _category = savedCategory == null || savedCategory.isEmpty
        ? null
        : savedCategory;
    _addressController = TextEditingController(text: initial?.address ?? '');
    _noteController = TextEditingController(text: initial?.note ?? '');
    _verdict = initial?.verdict;
    _tablePhotoPath = initial?.tablePhotoPath;
    for (final companion in initial?.companions ?? const <String>[]) {
      final name = companion.trim();
      if (name.isNotEmpty && !_companions.contains(name)) {
        _companions.add(name);
      }
    }
    if (initial?.lat != null && initial?.lng != null) {
      _location = LatLng(initial!.lat!, initial.lng!);
    }
    if (initial != null && initial.dishes.isNotEmpty) {
      for (final dish in initial.dishes) {
        _dishes.add(_DishDraft.fromDish(dish));
      }
    } else {
      _dishes.add(_DishDraft());
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _addressController.dispose();
    _noteController.dispose();
    _companionController.dispose();
    // 没保存就离开：清掉这次新复制进来的图，已经存过的旧图一张不动。
    if (_stagedPhotos.isNotEmpty) {
      unawaited(deleteDishPhotos(widget.photoStore, _stagedPhotos.toList()));
      _stagedPhotos.clear();
    }
    for (final dish in _dishes) {
      dish.dispose();
    }
    for (final dish in _retiredDishes) {
      dish.dispose();
    }
    super.dispose();
  }

  void _addDish() {
    if (_saving) return;
    setState(() => _dishes.add(_DishDraft()));
  }

  void _removeDish(_DishDraft dish) {
    if (_saving || dish.pickingPhoto || _dishes.length <= 1) return;
    final staged = dish.photoPath;
    if (staged != null && _stagedPhotos.remove(staged)) {
      unawaited(deleteDishPhotos(widget.photoStore, <String>[staged]));
    }
    setState(() {
      _dishes.remove(dish);
      _retiredDishes.add(dish);
    });
  }

  Future<void> _pickPhoto(_DishDraft draft) async {
    final store = widget.photoStore;
    if (store == null || _saving || draft.pickingPhoto) return;
    setState(() => draft.pickingPhoto = true);
    try {
      final picked = await store.pickFromGallery();
      if (!mounted) {
        if (picked != null) {
          unawaited(deleteDishPhotos(store, <String>[picked]));
        }
        return;
      }
      if (picked == null) {
        setState(() => draft.pickingPhoto = false);
        return;
      }
      if (!_dishes.contains(draft)) {
        setState(() => draft.pickingPhoto = false);
        await deleteDishPhotos(store, <String>[picked]);
        return;
      }
      final previous = draft.photoPath;
      setState(() {
        draft.photoPath = picked;
        draft.pickingPhoto = false;
        _stagedPhotos.add(picked);
      });
      // 换掉的是这次刚选、还没保存的图，可以直接清掉；
      // 原来就存着的图要等保存成功后才能删。
      if (previous != null && _stagedPhotos.remove(previous)) {
        await deleteDishPhotos(store, <String>[previous]);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => draft.pickingPhoto = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('照片没选上：$error')));
    }
  }

  void _removePhoto(_DishDraft draft) {
    if (_saving || draft.pickingPhoto) return;
    final previous = draft.photoPath;
    if (previous == null) return;
    setState(() => draft.photoPath = null);
    if (_stagedPhotos.remove(previous)) {
      unawaited(deleteDishPhotos(widget.photoStore, <String>[previous]));
    }
  }

  Future<void> _pickTablePhoto() async {
    final store = widget.photoStore;
    if (store == null || _saving || _pickingTablePhoto) return;
    setState(() => _pickingTablePhoto = true);
    try {
      final picked = await store.pickTablePhotoFromGallery();
      if (!mounted || _saving) {
        if (picked != null) {
          unawaited(deleteDishPhotos(store, <String>[picked]));
        }
        return;
      }
      if (picked == null) {
        setState(() => _pickingTablePhoto = false);
        return;
      }
      final previous = _tablePhotoPath;
      setState(() {
        _tablePhotoPath = picked;
        _pickingTablePhoto = false;
        _stagedPhotos.add(picked);
      });
      // 和菜品照片一样：刚选未保存的可以马上换掉，已保存的等落库后再清。
      if (previous != null && _stagedPhotos.remove(previous)) {
        await deleteDishPhotos(store, <String>[previous]);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _pickingTablePhoto = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('同席照没选上：$error')));
    }
  }

  void _removeTablePhoto() {
    if (_saving || _pickingTablePhoto) return;
    final previous = _tablePhotoPath;
    if (previous == null) return;
    setState(() => _tablePhotoPath = null);
    if (_stagedPhotos.remove(previous)) {
      unawaited(deleteDishPhotos(widget.photoStore, <String>[previous]));
    }
  }

  Future<void> _pickOnMap() async {
    final provider = widget.mapProvider;
    if (provider == null || _saving) return;
    var initial = _location ?? kDefaultMapCenter;
    if (_location == null) {
      try {
        initial = await widget.locationCache?.readLastLocation() ?? initial;
      } catch (_) {
        // 没有上次的定位就从默认镜头开始。
      }
    }
    if (!mounted) return;
    final picked = await Navigator.of(context).push<PickedPlace>(
      MaterialPageRoute<PickedPlace>(
        builder: (_) => MapPickerPage(
          provider: provider,
          initial: initial,
          initialKeyword: _nameController.text.trim(),
          locationCache: widget.locationCache,
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _location = picked.location;
      if (picked.address != null) {
        _addressController.text = picked.address!.trim();
      }
      final pickedName = picked.name?.trim();
      if (pickedName != null &&
          pickedName.isNotEmpty &&
          _nameController.text.trim().isEmpty) {
        _nameController.text = pickedName;
      }
    });
  }

  void _clearLocation() {
    if (_saving) return;
    setState(() => _location = null);
  }

  /// 一次可以记几个人：顿号、逗号或半角逗号隔开，同一顿饭里同一个人只记一次。
  void _addCompanionsFromInput() {
    if (_saving) return;
    final parts = _companionController.text.split(RegExp(r'[、,，]'));
    if (parts.every((String part) => part.trim().isEmpty)) return;
    _companionController.clear();
    final next = <String>[..._companions];
    for (final part in parts) {
      final name = part.trim();
      if (name.isEmpty || next.contains(name)) continue;
      next.add(name);
    }
    if (next.length == _companions.length) return;
    setState(() {
      _companions
        ..clear()
        ..addAll(next);
    });
  }

  void _removeCompanion(String name) {
    if (_saving) return;
    setState(() => _companions.remove(name));
  }

  Future<void> _save() async {
    if (_saving) return;
    final valid = _formKey.currentState?.validate() ?? false;
    if (!valid) return;
    setState(() => _saving = true);

    final initial = widget.initial;
    final originalPhotos = <String>{
      for (final dish in initial?.dishes ?? const <Dish>[])
        if (dish.photoPath != null) dish.photoPath!,
      if (initial?.tablePhotoPath != null) initial!.tablePhotoPath!,
    };
    // 输入框里刚敲完、还没来得及点「加上」的名字，一并算进这次保存。
    final companions = <String>[..._companions];
    for (final part in _companionController.text.split(RegExp(r'[、,，]'))) {
      final name = part.trim();
      if (name.isEmpty || companions.contains(name)) continue;
      companions.add(name);
    }
    final shop = Shop(
      id: initial?.id,
      name: _nameController.text,
      lat: _location?.latitude,
      lng: _location?.longitude,
      address: _addressController.text,
      category: _category,
      verdict: _verdict,
      note: _noteController.text,
      tablePhotoPath: _tablePhotoPath,
      companions: companions,
      dishes: <Dish>[
        for (final draft in _dishes)
          Dish(
            id: draft.id,
            name: draft.nameController.text,
            verdict: draft.verdict,
            note: draft.noteController.text,
            photoPath: draft.photoPath,
          ),
      ],
    );

    try {
      if (_editing) {
        await widget.store.updateShop(shop);
      } else {
        await widget.store.addShop(shop);
      }
      // 已经落库：这次新选的照片归新记录，不再是待清理的草稿。
      _stagedPhotos.clear();
      final keptPhotos = <String>{
        for (final dish in shop.dishes)
          if (dish.photoPath != null) dish.photoPath!,
        if (shop.tablePhotoPath != null) shop.tablePhotoPath!,
      };
      await deleteDishPhotos(
        widget.photoStore,
        originalPhotos.where((String path) => !keptPhotos.contains(path)),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('没存上：$error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final initialCategory = widget.initial?.category?.trim();
    final legacyCategory =
        initialCategory != null &&
            initialCategory.isNotEmpty &&
            !shopCategoryPresets.contains(initialCategory) &&
            _category == initialCategory
        ? initialCategory
        : null;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: const BackButton(color: AppColors.textPrimary),
        title: Text(_editing ? '改一改这家店' : '记下这口馋'),
        titleTextStyle: textTheme.headlineSmall,
        centerTitle: false,
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const _SectionHeading(title: '店的基本', top: 4),
                TextFormField(
                  key: const ValueKey<String>('shop-name-field'),
                  controller: _nameController,
                  enabled: !_saving,
                  textInputAction: TextInputAction.next,
                  decoration: warmInputDecoration(
                    label: '哪家店（必填）',
                    hint: '巷口那家牛肉面',
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return '给这家店起个名字';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                Column(
                  key: const ValueKey<String>('shop-category-field'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const _FieldCaption('分类（选填，点一下选，再点取消）'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final preset in shopCategoryPresets)
                          _CategoryChoice(
                            choiceKey: ValueKey<String>(
                              'shop-category-$preset',
                            ),
                            label: preset,
                            selected: _category == preset,
                            enabled: !_saving,
                            onSelected: (bool selected) {
                              setState(
                                () => _category = selected ? preset : null,
                              );
                            },
                          ),
                        if (legacyCategory != null)
                          _CategoryChoice(
                            choiceKey: const ValueKey<String>(
                              'shop-category-legacy',
                            ),
                            label: '$legacyCategory（原记录）',
                            selected: true,
                            enabled: !_saving,
                            onSelected: (_) {
                              setState(() => _category = null);
                            },
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const _FieldCaption('这顿的馋度（选填）'),
                const SizedBox(height: 9),
                VerdictPicker(
                  key: const ValueKey<String>('shop-verdict-picker'),
                  value: _verdict,
                  onChanged: (value) {
                    if (_saving) return;
                    setState(() => _verdict = value);
                  },
                ),
                const SizedBox(height: 20),
                if (widget.mapProvider != null) ...<Widget>[
                  _LocationField(
                    location: _location,
                    enabled: !_saving,
                    onPick: _pickOnMap,
                    onClear: _clearLocation,
                  ),
                  const SizedBox(height: 20),
                ],
                TextFormField(
                  key: const ValueKey<String>('shop-address-field'),
                  controller: _addressController,
                  enabled: !_saving,
                  textInputAction: TextInputAction.next,
                  decoration: warmInputDecoration(
                    label: '地址或地标（选填）',
                    hint: '商圈、街道或地标',
                  ),
                ),
                _SectionHeading(
                  title: '馋的是哪一口',
                  hint: '至少记一道，招牌先写上。',
                  action: TextButton.icon(
                    key: const ValueKey<String>('add-dish-button'),
                    onPressed: _saving ? null : _addDish,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(
                      Icons.add_circle_outline_rounded,
                      size: 19,
                    ),
                    label: const Text('再记一口'),
                  ),
                ),
                for (var i = 0; i < _dishes.length; i++)
                  _DishEditor(
                    key: ObjectKey(_dishes[i]),
                    draft: _dishes[i],
                    index: i,
                    enabled: !_saving,
                    canRemove: _dishes.length > 1,
                    onRemove: () => _removeDish(_dishes[i]),
                    photoStore: widget.photoStore,
                    onPickPhoto: () => _pickPhoto(_dishes[i]),
                    onRemovePhoto: () => _removePhoto(_dishes[i]),
                    onVerdictChanged: (value) {
                      if (_saving) return;
                      setState(() => _dishes[i].verdict = value);
                    },
                  ),
                _SectionHeading(title: '同席照', hint: '整顿饭留一张，选填；只存在这台手机里。'),
                _TablePhotoField(
                  photoPath: _tablePhotoPath,
                  photoStore: widget.photoStore,
                  enabled: !_saving,
                  picking: _pickingTablePhoto,
                  onPick: _pickTablePhoto,
                  onRemove: _removeTablePhoto,
                ),
                _SectionHeading(
                  title: '那天和谁',
                  hint: '选填；名字只留在这台手机里，之后能按人翻出和他吃过的。',
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        key: const ValueKey<String>('shop-companion-input'),
                        controller: _companionController,
                        enabled: !_saving,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _addCompanionsFromInput(),
                        decoration: warmInputDecoration(
                          label: '同席的人（选填）',
                          hint: '名字，几个人用顿号隔开',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: OutlinedButton(
                        key: const ValueKey<String>('add-companion-button'),
                        onPressed: _saving ? null : _addCompanionsFromInput,
                        style: _photoOutlineStyle(),
                        child: const Text('加上'),
                      ),
                    ),
                  ],
                ),
                if (_companions.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: <Widget>[
                      for (final companion in _companions)
                        InputChip(
                          key: ValueKey<String>('companion-chip-$companion'),
                          label: Text(companion),
                          onDeleted: _saving
                              ? null
                              : () => _removeCompanion(companion),
                          backgroundColor: AppColors.warmWash,
                          side: const BorderSide(color: AppColors.border),
                          labelStyle: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                          deleteIcon: const Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: AppColors.textSecondary,
                          ),
                          visualDensity: const VisualDensity(
                            horizontal: -1,
                            vertical: -2,
                          ),
                        ),
                    ],
                  ),
                ],
                _SectionHeading(
                  title: '那天的记忆',
                  hint: '那天等了多久、聊了什么、后来还记得什么，随手写给自己看。',
                ),
                TextFormField(
                  key: const ValueKey<String>('shop-note-field'),
                  controller: _noteController,
                  enabled: !_saving,
                  minLines: 3,
                  maxLines: 5,
                  textInputAction: TextInputAction.newline,
                  decoration: warmInputDecoration(
                    label: '那天的记忆（选填）',
                    hint: '比如：周末排队四十分钟，下次点微辣…',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        color: AppColors.background,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            child: FilledButton.icon(
              key: const ValueKey<String>('save-shop-button'),
              onPressed: _saving ? null : _save,
              style: warmFilledButtonStyle(),
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_rounded),
              label: Text(_saving ? '正在记下…' : (_editing ? '保存修改' : '记下这口馋')),
            ),
          ),
        ),
      ),
    );
  }
}

class _DishDraft {
  _DishDraft({
    this.id,
    this.verdict,
    this.photoPath,
    String name = '',
    String note = '',
  }) : nameController = TextEditingController(text: name),
       noteController = TextEditingController(text: note);

  factory _DishDraft.fromDish(Dish dish) {
    return _DishDraft(
      id: dish.id,
      verdict: dish.verdict,
      photoPath: dish.photoPath,
      name: dish.name,
      note: dish.note ?? '',
    );
  }

  final int? id;
  String? photoPath;
  final TextEditingController nameController;
  final TextEditingController noteController;
  int? verdict;
  bool pickingPhoto = false;

  void dispose() {
    nameController.dispose();
    noteController.dispose();
  }
}

class _DishEditor extends StatelessWidget {
  const _DishEditor({
    super.key,
    required this.draft,
    required this.index,
    required this.enabled,
    required this.canRemove,
    required this.onRemove,
    required this.onVerdictChanged,
    required this.photoStore,
    required this.onPickPhoto,
    required this.onRemovePhoto,
  });

  final _DishDraft draft;
  final int index;
  final bool enabled;
  final bool canRemove;
  final VoidCallback onRemove;
  final ValueChanged<int?> onVerdictChanged;
  final DishPhotoStore? photoStore;
  final VoidCallback onPickPhoto;
  final VoidCallback onRemovePhoto;

  @override
  Widget build(BuildContext context) {
    final verdict = draft.verdict;
    final photoPath = draft.photoPath;
    final localPhoto = photoStore?.localPath(photoPath);
    final photoActionsEnabled = enabled && !draft.pickingPhoto;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.warmWash,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '第 ${index + 1} 道',
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              if (canRemove)
                IconButton(
                  key: ValueKey<String>('remove-dish-$index'),
                  onPressed: enabled ? onRemove : null,
                  tooltip: '删掉这道菜',
                  visualDensity: VisualDensity.compact,
                  color: AppColors.textSecondary,
                  icon: const Icon(Icons.close_rounded, size: 20),
                )
              else
                const SizedBox(height: 32),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextFormField(
              key: ValueKey<String>('dish-name-field-$index'),
              controller: draft.nameController,
              enabled: enabled,
              textInputAction: TextInputAction.next,
              decoration: warmInputDecoration(label: '这一口（必填）', hint: '招牌牛肉面'),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '这道菜叫什么？';
                }
                return null;
              },
            ),
          ),
          const SizedBox(height: 10),
          if (photoPath == null)
            OutlinedButton.icon(
              key: ValueKey<String>('dish-pick-photo-$index'),
              onPressed: photoActionsEnabled && photoStore != null
                  ? onPickPhoto
                  : null,
              style: _photoOutlineStyle(),
              icon: draft.pickingPhoto
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_photo_alternate_outlined, size: 19),
              label: Text(draft.pickingPhoto ? '正在选照片…' : '加一张照片'),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 88,
                    height: 88,
                    color: AppColors.background,
                    child: localPhoto == null
                        ? const _PhotoUnavailable()
                        : Image.file(
                            File(localPhoto),
                            key: ValueKey<String>('dish-photo-preview-$index'),
                            fit: BoxFit.cover,
                            errorBuilder: (
                              BuildContext context,
                              Object error,
                              StackTrace? stackTrace,
                            ) => const _PhotoUnavailable(),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      OutlinedButton.icon(
                        key: ValueKey<String>('dish-pick-photo-$index'),
                        onPressed: photoActionsEnabled ? onPickPhoto : null,
                        style: _photoOutlineStyle(),
                        icon: draft.pickingPhoto
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                              ),
                        label: Text(draft.pickingPhoto ? '正在选…' : '换一张'),
                      ),
                      TextButton.icon(
                        key: ValueKey<String>('dish-remove-photo-$index'),
                        onPressed: photoActionsEnabled ? onRemovePhoto : null,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.danger,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.close_rounded, size: 17),
                        label: const Text('去掉'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          const SizedBox(height: 14),
          const _FieldCaption('这一口的馋度（选填）'),
          const SizedBox(height: 8),
          VerdictPicker(
            key: ValueKey<String>('dish-verdict-picker-$index'),
            value: verdict,
            compact: true,
            onChanged: onVerdictChanged,
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextFormField(
              key: ValueKey<String>('dish-note-field-$index'),
              controller: draft.noteController,
              enabled: enabled,
              minLines: 1,
              maxLines: 3,
              decoration: warmInputDecoration(
                label: '这一口的记忆（选填）',
                hint: '分量、口味、下次点什么',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TablePhotoField extends StatelessWidget {
  const _TablePhotoField({
    required this.photoPath,
    required this.photoStore,
    required this.enabled,
    required this.picking,
    required this.onPick,
    required this.onRemove,
  });

  final String? photoPath;
  final DishPhotoStore? photoStore;
  final bool enabled;
  final bool picking;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final localPhoto = photoStore?.localPath(photoPath);
    final actionsEnabled = enabled && !picking;
    return Container(
      key: const ValueKey<String>('table-photo-field'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: photoPath == null
          ? Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey<String>('table-photo-pick-button'),
                onPressed: actionsEnabled && photoStore != null ? onPick : null,
                style: _photoOutlineStyle(),
                icon: picking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.people_alt_outlined, size: 19),
                label: Text(picking ? '正在选同席照…' : '加一张同席照'),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AspectRatio(
                    aspectRatio: 16 / 10,
                    child: ColoredBox(
                      color: AppColors.background,
                      child: localPhoto == null
                          ? const _PhotoUnavailable()
                          : Image.file(
                              File(localPhoto),
                              key: const ValueKey<String>(
                                'table-photo-preview',
                              ),
                              fit: BoxFit.cover,
                              errorBuilder: (
                                BuildContext context,
                                Object error,
                                StackTrace? stackTrace,
                              ) => const _PhotoUnavailable(),
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    OutlinedButton.icon(
                      key: const ValueKey<String>('table-photo-pick-button'),
                      onPressed: actionsEnabled && photoStore != null
                          ? onPick
                          : null,
                      style: _photoOutlineStyle(),
                      icon: picking
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.photo_library_outlined, size: 18),
                      label: Text(picking ? '正在选…' : '换一张'),
                    ),
                    TextButton.icon(
                      key: const ValueKey<String>('table-photo-remove-button'),
                      onPressed: actionsEnabled ? onRemove : null,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.close_rounded, size: 17),
                      label: const Text('去掉'),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

class _LocationField extends StatelessWidget {
  const _LocationField({
    required this.location,
    required this.enabled,
    required this.onPick,
    required this.onClear,
  });

  final LatLng? location;
  final bool enabled;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final point = location;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const _FieldCaption('在哪儿馋的（选填）'),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: AppColors.warmWash,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.location_on_outlined,
                      size: 20,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          point == null ? '还没标位置' : '位置已标好',
                          style: textTheme.bodyMedium?.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          point == null
                              ? '标一下，附近才排得出来。'
                              : '${point.latitude.toStringAsFixed(5)}, '
                                    '${point.longitude.toStringAsFixed(5)}',
                          style: textTheme.bodySmall?.copyWith(fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  if (point != null)
                    IconButton(
                      key: const ValueKey<String>('clear-location-button'),
                      onPressed: enabled ? onClear : null,
                      tooltip: '清掉位置',
                      visualDensity: VisualDensity.compact,
                      color: AppColors.textSecondary,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    )
                  else
                    const SizedBox(width: 4),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const ValueKey<String>('pick-location-button'),
                  onPressed: enabled ? onPick : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.border),
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.map_outlined, size: 19),
                  label: Text(point == null ? '在地图上选位置' : '重新选位置'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    this.hint,
    this.action,
    this.top = 26,
  });

  final String title;
  final String? hint;
  final Widget? action;
  final double top;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: textTheme.titleMedium),
                if (hint != null) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(hint!, style: textTheme.bodySmall),
                ],
              ],
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

class _FieldCaption extends StatelessWidget {
  const _FieldCaption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 13,
        height: 1.4,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

ButtonStyle _photoOutlineStyle() {
  return OutlinedButton.styleFrom(
    foregroundColor: AppColors.primary,
    side: const BorderSide(color: AppColors.border),
    visualDensity: VisualDensity.compact,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  );
}

class _PhotoUnavailable extends StatelessWidget {
  const _PhotoUnavailable();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.warmWash,
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: AppColors.textSecondary,
          size: 26,
        ),
      ),
    );
  }
}

class _CategoryChoice extends StatelessWidget {
  const _CategoryChoice({
    required this.choiceKey,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final Key choiceKey;
  final String label;
  final bool selected;
  final bool enabled;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      key: choiceKey,
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: enabled ? onSelected : null,
      backgroundColor: AppColors.card,
      selectedColor: AppColors.warmWash,
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
      labelStyle: TextStyle(
        color: selected ? AppColors.primary : AppColors.textSecondary,
        fontSize: 13,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      ),
    );
  }
}
