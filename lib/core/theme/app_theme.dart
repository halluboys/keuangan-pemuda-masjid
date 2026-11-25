import 'package:flutter/material.dart';

const pilihanTema = {
  ThemeMode.system: 'Sistem',
  ThemeMode.light: 'Terang',
  ThemeMode.dark: 'Gelap',
};

ThemeMode bacaTema(String nilai) =>
    ThemeMode.values.asNameMap()[nilai] ?? ThemeMode.system;

ThemeData temaPemuda({Brightness brightness = Brightness.light}) {
  const biru = Color(0xFF365E91);
  final dasar = ColorScheme.fromSeed(seedColor: biru, brightness: brightness);
  final gelap = brightness == Brightness.dark;
  final colors = gelap
      ? dasar.copyWith(
          surface: const Color(0xFF151F2E),
          surfaceDim: const Color(0xFF151F2E),
          surfaceContainerLow: const Color(0xFF1B293D),
          surfaceContainer: const Color(0xFF223148),
          surfaceContainerHigh: const Color(0xFF2A3A53),
          outlineVariant: const Color(0xFF3C4D67),
        )
      : dasar.copyWith(
          primary: biru,
          primaryContainer: const Color(0xFFD8E7FB),
          secondaryContainer: const Color(0xFFE8EFF9),
          surface: Colors.white,
          surfaceContainerLow: Colors.white,
          outlineVariant: const Color(0xFFD6E0EF),
        );
  final latar = gelap ? colors.surface : const Color(0xFFF4F8FD);
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: latar,
    fontFamily: 'Poppins',
    appBarTheme: AppBarTheme(
      backgroundColor: latar,
      foregroundColor: colors.onSurface,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: 'Poppins',
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: colors.onSurface,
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
        minimumSize: const Size(0, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: gelap ? colors.surfaceContainerLow : colors.surface,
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
