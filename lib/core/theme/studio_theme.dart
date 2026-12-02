import 'package:flutter/material.dart';

abstract final class StudioColors {
  static const forest = Color(0xFF173E34);
  static const forestLight = Color(0xFF2F6857);
  static const gold = Color(0xFFAD9052);
  static const paper = Color(0xFFF6F5F0);
  static const ink = Color(0xFF252C29);
  static const muted = Color(0xFF67716C);
  static const night = Color(0xFF111B17);
}

abstract final class StudioSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 48.0;
  static const radius = 10.0;
  static const compactWidth = 720.0;
  static const expandedWidth = 1100.0;
}

abstract final class StudioTheme {
  static ThemeData build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: StudioColors.forest,
      brightness: brightness,
      primary: dark ? const Color(0xFF9ECDB6) : StudioColors.forest,
      secondary: dark ? const Color(0xFFD9BE82) : const Color(0xFF715B2B),
      surface: dark ? const Color(0xFF18241E) : const Color(0xFFFFFEFA),
      onSurface: dark ? const Color(0xFFE7EBE5) : StudioColors.ink,
      outline: dark ? const Color(0xFF7C8C82) : const Color(0xFF7C8980),
      outlineVariant: dark ? const Color(0xFF35463C) : const Color(0xFFDDDFD7),
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Manrope',
      brightness: brightness,
    );
    final text = base.textTheme.copyWith(
      displaySmall: TextStyle(
        fontFamily: 'SourceSerif4',
        fontSize: 38,
        height: 1.18,
        letterSpacing: -1.2,
        color: scheme.onSurface,
      ),
      headlineMedium: TextStyle(
        fontFamily: 'SourceSerif4',
        fontSize: 30,
        height: 1.25,
        letterSpacing: -.5,
        color: scheme.onSurface,
      ),
      titleLarge: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.4,
        color: scheme.onSurface,
      ),
      titleMedium: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 15,
        fontWeight: FontWeight.w700,
        height: 1.5,
        color: scheme.onSurface,
      ),
      bodyLarge: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 15,
        height: 1.65,
        color: scheme.onSurface,
      ),
      bodyMedium: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 13,
        height: 1.6,
        color: scheme.onSurface,
      ),
      bodySmall: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 12,
        height: 1.5,
        color: scheme.onSurfaceVariant,
      ),
      labelLarge: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 13,
        fontWeight: FontWeight.w700,
        letterSpacing: .1,
        color: scheme.onSurface,
      ),
      labelSmall: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.4,
        color: scheme.onSurfaceVariant,
      ),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: dark ? StudioColors.night : StudioColors.paper,
      splashFactory: InkSparkle.splashFactory,
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? StudioColors.night : StudioColors.paper,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleMedium,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: border.copyWith(
          borderSide: BorderSide(color: scheme.error),
        ),
        labelStyle: text.bodyMedium,
        floatingLabelStyle: text.labelLarge,
        errorMaxLines: 3,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          elevation: 0,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          textStyle: text.labelLarge,
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(StudioSpace.radius),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        titleTextStyle: text.titleLarge,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        elevation: 0,
        indicatorColor: scheme.primary.withValues(alpha: .09),
        labelTextStyle: WidgetStatePropertyAll(text.bodySmall),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.outlineVariant,
      ),
    );
  }
}
