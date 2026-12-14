import 'package:flutter/material.dart';

const pilihanTema = {
  ThemeMode.system: 'Sistem',
  ThemeMode.light: 'Terang',
  ThemeMode.dark: 'Gelap',
};

const temaBawaan = ThemeMode.light;

ThemeMode bacaTema(String nilai) =>
    ThemeMode.values.asNameMap()[nilai] ?? temaBawaan;

ThemeData temaPemuda({Brightness brightness = Brightness.light}) {
  const biru = Color(0xFF365E91);
  final dasar = ColorScheme.fromSeed(seedColor: biru, brightness: brightness);
  final gelap = brightness == Brightness.dark;
  final colors = gelap
      ? dasar.copyWith(
          surface: const Color(0xFF1C1C1C),
          surfaceDim: const Color(0xFF1C1C1C),
          surfaceBright: const Color(0xFF383838),
          surfaceContainerLowest: const Color(0xFF181818),
          surfaceContainerLow: const Color(0xFF262626),
          surfaceContainer: const Color(0xFF282828),
          surfaceContainerHigh: const Color(0xFF2A2A2A),
          surfaceContainerHighest: const Color(0xFF303030),
          onSurface: const Color(0xFFE6E6E6),
          onSurfaceVariant: const Color(0xFFAAAAAA),
          outline: const Color(0xFF858585),
          outlineVariant: const Color(0xFF383838),
          primary: const Color(0xFF75B5FA),
          onPrimary: const Color(0xFF102C4A),
          primaryContainer: const Color(0xFF263D55),
          onPrimaryContainer: const Color(0xFFDBECFF),
        )
      : dasar.copyWith(
          primary: const Color(0xFF2966A5),
          primaryContainer: const Color(0xFFE8F2FD),
          onPrimaryContainer: const Color(0xFF173B63),
          secondaryContainer: const Color(0xFFE8F2FD),
          onSecondaryContainer: const Color(0xFF173B63),
          surface: Colors.white,
          surfaceContainerLow: Colors.white,
          outlineVariant: const Color(0xFFD6E0EF),
        );
  final latar = colors.surface;
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: latar,
    fontFamily: 'Plus Jakarta Sans',
    textTheme: const TextTheme(
      bodyLarge: TextStyle(fontSize: 16, height: 1.5),
      bodyMedium: TextStyle(fontSize: 14, height: 1.5),
      bodySmall: TextStyle(fontSize: 13, height: 1.45),
      headlineSmall: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.25,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        height: 1.35,
      ),
      labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      labelSmall: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: latar,
      foregroundColor: colors.onSurface,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'Plus Jakarta Sans',
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      color: gelap ? colors.surfaceContainerLow : colors.surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      minVerticalPadding: 8,
      subtitleTextStyle: TextStyle(
        fontFamily: 'Plus Jakarta Sans',
        color: colors.onSurfaceVariant,
        fontSize: 13,
        height: 1.4,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      backgroundColor: gelap ? colors.surfaceContainer : colors.surface,
      indicatorColor: colors.primaryContainer,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? colors.onPrimaryContainer
              : colors.onSurfaceVariant,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: gelap
            ? const Color(0xFFA8D1FF)
            : const Color(0xFF8DC3F7),
        foregroundColor: const Color(0xFF102C4A),
        textStyle: const TextStyle(
          fontFamily: 'Plus Jakarta Sans',
          fontWeight: FontWeight.w700,
        ),
        minimumSize: const Size(0, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.primaryContainer
              : colors.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.onPrimaryContainer
              : colors.onSurface,
        ),
        side: WidgetStatePropertyAll(BorderSide(color: colors.outlineVariant)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: gelap ? colors.surfaceContainer : const Color(0xFFF8FAFD),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: gelap ? colors.outline : colors.outlineVariant,
        ),
      ),
    ),
  );
}
