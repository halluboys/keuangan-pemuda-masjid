import 'package:flutter/material.dart';

ThemeData temaPemuda({Brightness brightness = Brightness.light}) {
  const hijau = Color(0xFF27593B);
  final dasar = ColorScheme.fromSeed(seedColor: hijau, brightness: brightness);
  final gelap = brightness == Brightness.dark;
  final colors = gelap
      ? dasar.copyWith(
          primary: const Color(0xFFAAC5B2),
          onPrimary: const Color(0xFF25382D),
          primaryContainer: const Color(0xFF374A3E),
          onPrimaryContainer: const Color(0xFFC9DBCE),
          secondary: const Color(0xFFB3C4B9),
          onSecondary: const Color(0xFF293830),
          secondaryContainer: const Color(0xFF38443D),
          onSecondaryContainer: const Color(0xFFCEDBD1),
          surface: const Color(0xFF202823),
          surfaceDim: const Color(0xFF202823),
          surfaceBright: const Color(0xFF39443D),
          surfaceContainerLowest: const Color(0xFF1C2420),
          surfaceContainerLow: const Color(0xFF2A332E),
          surfaceContainer: const Color(0xFF2E3832),
          surfaceContainerHigh: const Color(0xFF344039),
          surfaceContainerHighest: const Color(0xFF39443D),
          surfaceTint: const Color(0xFFAAC5B2),
          onSurface: const Color(0xFFE3E8E4),
          onSurfaceVariant: const Color(0xFFBAC8BE),
          outline: const Color(0xFF83968A),
          outlineVariant: const Color(0xFF4B5A51),
          error: const Color(0xFFD7ABA7),
          onError: const Color(0xFF392827),
          errorContainer: const Color(0xFF493735),
          onErrorContainer: const Color(0xFFE1C1BE),
        )
      : dasar.copyWith(
          primary: hijau,
          primaryContainer: const Color(0xFFCCE7BD),
          onPrimaryContainer: const Color(0xFF192C22),
          secondaryContainer: const Color(0xFFE9F5E4),
          onSecondaryContainer: hijau,
          surface: Colors.white,
          surfaceContainerLow: Colors.white,
          onSurface: const Color(0xFF192C22),
          onSurfaceVariant: const Color(0xFF4F6256),
          outline: const Color(0xFF4F6256),
          outlineVariant: const Color(0xFFDDE7DA),
          error: const Color(0xFF9B463B),
          errorContainer: const Color(0xFFFFEFE7),
          onErrorContainer: const Color(0xFF9B463B),
        );
  final latar = gelap ? colors.surface : const Color(0xFFF8F9F3);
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
        backgroundColor: gelap ? const Color(0xFF446650) : null,
        foregroundColor: gelap ? colors.onSurface : null,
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
