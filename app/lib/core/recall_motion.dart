import 'package:material_ui/material_ui.dart';

/// 「回味」表现层的三组动效时长。
///
/// 减弱动态时用 [reduced]：所有时长归零，页面和弹窗直接停在终态。
class RecallMotion {
  const RecallMotion({
    required this.enabled,
    required this.enterDuration,
    required this.flipDuration,
    required this.unlockDuration,
    required this.unlockReadyAt,
  });

  static const RecallMotion standard = RecallMotion(
    enabled: true,
    enterDuration: Duration(milliseconds: 520),
    flipDuration: Duration(milliseconds: 300),
    unlockDuration: Duration(milliseconds: 1120),
    unlockReadyAt: Duration(milliseconds: 1000),
  );

  static const RecallMotion reduced = RecallMotion(
    enabled: false,
    enterDuration: Duration.zero,
    flipDuration: Duration.zero,
    unlockDuration: Duration.zero,
    unlockReadyAt: Duration.zero,
  );

  final bool enabled;
  final Duration enterDuration;
  final Duration flipDuration;
  final Duration unlockDuration;
  final Duration unlockReadyAt;

  static RecallMotion resolve(BuildContext context) {
    final disable = MediaQuery.disableAnimationsOf(context);
    return disable ? reduced : standard;
  }
}
