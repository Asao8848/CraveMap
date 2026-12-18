import 'package:material_ui/material_ui.dart';

/// 暖色基线：奶油底、陶土橙、橄榄绿。
abstract final class AppColors {
  static const background = Color(0xFFFFF8EF);
  static const card = Color(0xFFFFFDF9);
  static const primary = Color(0xFFD97A4A);
  static const secondary = Color(0xFF7A9B76);
  static const textPrimary = Color(0xFF3E2C23);
  static const textSecondary = Color(0xFF8A7468);
  static const border = Color(0xFFEADFD3);
  static const warmWash = Color(0xFFFFEEE1);
  static const softGreen = Color(0xFFE8EFE3);
  static const danger = Color(0xFFB5523B);
}

/// 霞鹜文楷只用在标题、店名、空状态；正文仍走系统字。
const String kDisplayFont = 'LXGWWenKai';

ThemeData buildWarmTheme() {
  final colorScheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.light,
      ).copyWith(
        primary: AppColors.primary,
        onPrimary: Colors.white,
        secondary: AppColors.secondary,
        onSecondary: Colors.white,
        surface: AppColors.card,
        onSurface: AppColors.textPrimary,
        onSurfaceVariant: AppColors.textSecondary,
        outline: const Color(0xFFD8C9B9),
        outlineVariant: AppColors.border,
        error: AppColors.danger,
        onError: Colors.white,
        surfaceContainerLowest: AppColors.card,
        surfaceContainerLow: AppColors.background,
        surfaceContainer: AppColors.warmWash,
        surfaceContainerHigh: AppColors.warmWash,
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppColors.background,
  );

  TextStyle display(double size) => TextStyle(
    fontFamily: kDisplayFont,
    fontSize: size,
    height: 1.3,
    fontWeight: FontWeight.w400,
    color: AppColors.textPrimary,
  );

  final textTheme = base.textTheme.copyWith(
    headlineLarge: display(32),
    headlineMedium: display(28),
    headlineSmall: display(24),
    titleLarge: display(22),
    titleMedium: display(20),
    titleSmall: display(18),
    bodyLarge: base.textTheme.bodyLarge?.copyWith(
      fontSize: 16,
      height: 1.55,
      color: AppColors.textPrimary,
    ),
    bodyMedium: base.textTheme.bodyMedium?.copyWith(
      fontSize: 15,
      height: 1.55,
      color: AppColors.textPrimary,
    ),
    bodySmall: base.textTheme.bodySmall?.copyWith(
      fontSize: 13,
      height: 1.45,
      color: AppColors.textSecondary,
    ),
    labelLarge: base.textTheme.labelLarge?.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w600,
    ),
  );

  return base.copyWith(textTheme: textTheme);
}

OutlineInputBorder _warmBorder(Color color, {double width = 1}) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color, width: width),
    );

InputDecoration warmInputDecoration({
  required String label,
  String? hint,
  String? helper,
  String? errorText,
  Widget? suffixIcon,
}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    helperText: helper,
    errorText: errorText,
    helperMaxLines: 3,
    suffixIcon: suffixIcon,
    filled: true,
    fillColor: AppColors.card,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    labelStyle: const TextStyle(color: AppColors.textSecondary),
    hintStyle: const TextStyle(color: Color(0xFFB5A498)),
    helperStyle: const TextStyle(color: AppColors.textSecondary, height: 1.35),
    errorMaxLines: 3,
    border: _warmBorder(AppColors.border),
    enabledBorder: _warmBorder(AppColors.border),
    focusedBorder: _warmBorder(AppColors.primary, width: 1.6),
    errorBorder: _warmBorder(AppColors.danger),
    focusedErrorBorder: _warmBorder(AppColors.danger, width: 1.6),
  );
}

ButtonStyle warmFilledButtonStyle() {
  return FilledButton.styleFrom(
    backgroundColor: AppColors.primary,
    foregroundColor: Colors.white,
    disabledBackgroundColor: const Color(0xFFE7D3C5),
    disabledForegroundColor: Colors.white,
    minimumSize: const Size.fromHeight(56),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
  );
}
