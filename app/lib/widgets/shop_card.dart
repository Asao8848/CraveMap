import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/shop_filter.dart';
import '../core/theme.dart';
import '../data/dish_photo_store.dart';
import '../data/models.dart';
import 'verdict_widgets.dart';

class ShopCard extends StatelessWidget {
  const ShopCard({
    super.key,
    required this.shop,
    required this.onEdit,
    required this.onDelete,
    this.onXatie,
    this.distanceLabel,
    this.photoStore,
  });

  final Shop shop;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onXatie;
  final String? distanceLabel;
  final DishPhotoStore? photoStore;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final verdict = shop.verdict;
    final category = shop.category;
    final address = shop.address;
    final note = shop.note;
    final tablePhoto = photoStore?.localPath(shop.tablePhotoPath);
    final distance = distanceLabel;
    final companions = normalizeCompanions(shop.companions);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x143E2C23),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onEdit,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        shop.name,
                        style: textTheme.titleLarge?.copyWith(fontSize: 23),
                      ),
                    ),
                    if (verdict != null) ...<Widget>[
                      const SizedBox(width: 10),
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: VerdictBadge(verdict: verdict),
                      ),
                    ],
                  ],
                ),
                if (distance != null && distance.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.near_me_outlined,
                        size: 15,
                        color: AppColors.secondary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        distance,
                        style: const TextStyle(
                          color: AppColors.secondary,
                          fontSize: 13.5,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 5),
                      const Text(
                        '离你',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ],
                if (category != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.softGreen,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      category,
                      style: const TextStyle(
                        color: Color(0xFF526A4D),
                        fontSize: 12,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                if (companions.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      const Icon(
                        Icons.people_alt_outlined,
                        size: 15,
                        color: AppColors.textSecondary,
                      ),
                      for (final companion in companions)
                        Container(
                          key: ValueKey<String>(
                            'companion-tag-${shop.id}-$companion',
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.warmWash,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            companion,
                            style: const TextStyle(
                              color: Color(0xFF8A5A3B),
                              fontSize: 12,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (address != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.location_on_outlined,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          address,
                          style: textTheme.bodySmall?.copyWith(fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                ],
                if (tablePhoto != null) ...<Widget>[
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: AspectRatio(
                      aspectRatio: 16 / 10,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          Image.file(
                            File(tablePhoto),
                            key: ValueKey<String>('table-photo-${shop.id}'),
                            fit: BoxFit.cover,
                            errorBuilder: (
                              BuildContext context,
                              Object error,
                              StackTrace? stackTrace,
                            ) => const _DishPhotoFallback(),
                          ),
                          Positioned(
                            left: 10,
                            bottom: 10,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xB33E2C23),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                child: Text(
                                  '同席照',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    height: 1.2,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (shop.dishes.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          '馋的是哪一口',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 7),
                        for (var i = 0; i < shop.dishes.length; i++)
                          Padding(
                            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                            child: _DishLine(
                              shopId: shop.id,
                              dish: shop.dishes[i],
                              photoStore: photoStore,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (note != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
                    decoration: BoxDecoration(
                      color: AppColors.warmWash,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Text(
                      note,
                      style: textTheme.bodyMedium?.copyWith(
                        fontSize: 14,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: <Widget>[
                    TextButton.icon(
                      key: ValueKey<String>('edit-shop-${shop.id}'),
                      onPressed: onEdit,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.secondary,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 17),
                      label: const Text('编辑'),
                    ),
                    const SizedBox(width: 2),
                    if (onXatie != null) ...<Widget>[
                      TextButton.icon(
                        key: ValueKey<String>('xatie-shop-${shop.id}'),
                        onPressed: onXatie,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(
                          Icons.confirmation_number_outlined,
                          size: 17,
                        ),
                        label: const Text('留一帖'),
                      ),
                      const SizedBox(width: 2),
                    ],
                    TextButton.icon(
                      key: ValueKey<String>('delete-shop-${shop.id}'),
                      onPressed: onDelete,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('删除'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DishLine extends StatelessWidget {
  const _DishLine({
    required this.shopId,
    required this.dish,
    required this.photoStore,
  });

  final int? shopId;
  final Dish dish;
  final DishPhotoStore? photoStore;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final verdict = dish.verdict;
    final note = dish.note;
    final localPhoto = photoStore?.localPath(dish.photoPath);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (localPhoto != null) ...<Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: 50,
              height: 50,
              child: Image.file(
                File(localPhoto),
                key: ValueKey<String>('dish-photo-$shopId-${dish.id}'),
                fit: BoxFit.cover,
                errorBuilder: (
                  BuildContext context,
                  Object error,
                  StackTrace? stackTrace,
                ) => const _DishPhotoFallback(),
              ),
            ),
          ),
          const SizedBox(width: 9),
        ] else ...<Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.local_dining_outlined,
              size: 15,
              color: AppColors.secondary,
            ),
          ),
          const SizedBox(width: 7),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                dish.name,
                style: textTheme.bodyMedium?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    note,
                    style: textTheme.bodySmall?.copyWith(fontSize: 12.5),
                  ),
                ),
            ],
          ),
        ),
        if (verdict != null) ...<Widget>[
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: VerdictBadge(verdict: verdict),
          ),
        ],
      ],
    );
  }
}

class _DishPhotoFallback extends StatelessWidget {
  const _DishPhotoFallback();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.warmWash,
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          size: 19,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }
}
