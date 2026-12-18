import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/models.dart';

/// 馋度的小色块，列表和表单共用。
class VerdictBadge extends StatelessWidget {
  const VerdictBadge({super.key, required this.verdict});

  final int verdict;

  @override
  Widget build(BuildContext context) {
    final label = verdictLabel(verdict);
    if (label == null) return const SizedBox.shrink();
    final (background, foreground) = switch (verdict) {
      3 => (AppColors.primary, Colors.white),
      2 => (const Color(0xFFE6EFE0), const Color(0xFF4F704A)),
      1 => (const Color(0xFFFBEFD6), const Color(0xFF8A6424)),
      _ => (const Color(0xFFF3E3DD), const Color(0xFF8F5240)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          height: 1.2,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// 单选用；再点一次已选项可取消。value 为 null 表示还没评。
class VerdictPicker extends StatelessWidget {
  const VerdictPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final int? value;
  final ValueChanged<int?> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final verdict in verdictOptions)
          _VerdictOption(
            verdict: verdict,
            selected: value == verdict,
            compact: compact,
            onTap: () => onChanged(value == verdict ? null : verdict),
          ),
      ],
    );
  }
}

class _VerdictOption extends StatelessWidget {
  const _VerdictOption({
    required this.verdict,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final int verdict;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.primary : AppColors.card,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey<String>('verdict-option-$verdict'),
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 13 : 15,
              vertical: compact ? 7 : 9,
            ),
            child: Text(
              verdictLabels[verdict]!,
              style: TextStyle(
                color: selected ? Colors.white : AppColors.textPrimary,
                fontSize: compact ? 13 : 14,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
