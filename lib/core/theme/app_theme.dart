import 'package:material_ui/material_ui.dart';
import 'colors.dart';

class AppTheme {
  AppTheme._();

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.accent,
        secondary: AppColors.accentButton,
        surface: AppColors.dockBackground,
        onPrimary: AppColors.iconOnAccent,
        onSurface: AppColors.textPrimary,
      ),
      splashColor: AppColors.accent.withValues(alpha: 0.12),
      highlightColor: AppColors.accent.withValues(alpha: 0.06),
    );
  }
}
