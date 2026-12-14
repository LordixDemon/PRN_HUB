import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const ink = Color(0xFF0D0E10);
  static const graphite = Color(0xFF17191D);
  static const raised = Color(0xFF21242A);
  static const line = Color(0xFF30343A);
  static const orange = Color(0xFFFF9A2F);
  static const orangeSoft = Color(0xFFFFBC73);
  static const paper = Color(0xFFF5F2ED);
  static const smoke = Color(0xFFA9ADB4);

  /// Secondary text on TV: smoke is too dim to read from a sofa.
  static const mist = Color(0xFFD0D3D8);
  static const danger = Color(0xFFFF655F);
}

abstract final class AppTheme {
  static ThemeData get television {
    final base = dark;
    final focusOverlay = WidgetStateProperty.resolveWith<Color?>(
      (states) => states.contains(WidgetState.focused)
          ? AppColors.orange.withValues(alpha: 0.08)
          : null,
    );
    final focusSide = WidgetStateBorderSide.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? const BorderSide(color: AppColors.orange, width: 3)
          : const BorderSide(color: AppColors.line),
    );
    final buttonStyle = ButtonStyle(
      animationDuration: Duration.zero,
      minimumSize: const WidgetStatePropertyAll(Size(52, 52)),
      overlayColor: focusOverlay,
      side: focusSide,
    );
    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      textTheme: base.textTheme.copyWith(
        titleSmall: base.textTheme.titleSmall?.copyWith(fontSize: 16),
        titleMedium: base.textTheme.titleMedium?.copyWith(fontSize: 18),
        titleLarge: base.textTheme.titleLarge?.copyWith(fontSize: 24),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 16),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(fontSize: 18),
        labelLarge: base.textTheme.labelLarge?.copyWith(fontSize: 16),
      ),
      focusColor: AppColors.orange.withValues(alpha: 0.08),
      highlightColor: AppColors.orange.withValues(alpha: 0.08),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: AppColors.graphite,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        titleTextStyle: base.textTheme.titleLarge?.copyWith(fontSize: 22),
      ),
      iconButtonTheme: IconButtonThemeData(style: buttonStyle),
      filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
      outlinedButtonTheme: OutlinedButtonThemeData(style: buttonStyle),
      textButtonTheme: TextButtonThemeData(style: buttonStyle),
      chipTheme: base.chipTheme.copyWith(
        side: focusSide,
        labelStyle: const TextStyle(color: AppColors.paper, fontSize: 15),
        checkmarkColor: AppColors.orangeSoft,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      ),
    );
  }

  static ThemeData get dark {
    final scheme = const ColorScheme.dark(
      primary: AppColors.orange,
      onPrimary: Color(0xFF241400),
      secondary: AppColors.orangeSoft,
      onSecondary: AppColors.ink,
      surface: AppColors.graphite,
      onSurface: AppColors.paper,
      error: AppColors.danger,
      onError: AppColors.ink,
      outline: AppColors.line,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.ink,
      canvasColor: AppColors.ink,
      fontFamily: 'sans-serif',
    );

    return base.copyWith(
      textTheme: base.textTheme.copyWith(
        displaySmall: base.textTheme.displaySmall?.copyWith(
          fontFamily: 'sans-serif-condensed',
          fontWeight: FontWeight.w800,
          letterSpacing: -1.1,
          color: AppColors.paper,
        ),
        headlineLarge: base.textTheme.headlineLarge?.copyWith(
          fontFamily: 'sans-serif-condensed',
          fontWeight: FontWeight.w800,
          letterSpacing: -0.7,
        ),
        headlineMedium: base.textTheme.headlineMedium?.copyWith(
          fontFamily: 'sans-serif-condensed',
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.25,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.45),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.4),
        labelLarge: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
        ),
        labelSmall: base.textTheme.labelSmall?.copyWith(
          fontFamily: 'monospace',
          letterSpacing: 0.3,
          color: AppColors.smoke,
        ),
      ),
      appBarTheme: const AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: AppColors.ink,
        foregroundColor: AppColors.paper,
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: AppColors.graphite,
        indicatorColor: AppColors.orange.withValues(alpha: 0.18),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            color: selected ? AppColors.orangeSoft : AppColors.smoke,
            fontSize: 10.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? AppColors.orange : AppColors.smoke,
            size: 24,
          );
        }),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: AppColors.graphite,
        selectedColor: AppColors.orange.withValues(alpha: 0.18),
        side: const BorderSide(color: AppColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: const TextStyle(color: AppColors.paper),
        secondaryLabelStyle: const TextStyle(
          color: AppColors.orangeSoft,
          fontWeight: FontWeight.w700,
        ),
        checkmarkColor: AppColors.orangeSoft,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.graphite,
        hintStyle: const TextStyle(color: AppColors.smoke),
        prefixIconColor: AppColors.smoke,
        suffixIconColor: AppColors.smoke,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.orange, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.orange,
      ),
      dividerTheme: const DividerThemeData(color: AppColors.line),
    );
  }
}
