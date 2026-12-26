import 'package:flutter/material.dart';

/// Futuristic dark-first Material 3 design system for NEXCLIP Windows Desktop.
class NexclipTheme {
  static const Color bgDeep = Color(0xFF060913);
  static const Color bgSurface = Color(0xFF0C1324);
  static const Color bgElevated = Color(0xFF131D36);
  static const Color borderGlow = Color(0xFF1E2D52);
  static const Color cyanAccent = Color(0xFF00E5FF);
  static const Color electricBlue = Color(0xFF2979FF);
  static const Color emerald = Color(0xFF00E676);
  static const Color amber = Color(0xFFFFB300);
  static const Color coralRed = Color(0xFFFF5252);
  static const Color textPrimary = Color(0xFFF3F7FF);
  static const Color textSecondary = Color(0xFF94A3C8);

  static const LinearGradient cardGradient = LinearGradient(
    colors: [Color(0xFF101933), Color(0xFF0A1022)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static ThemeData darkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bgDeep,
      colorScheme: const ColorScheme.dark(
        primary: cyanAccent,
        secondary: electricBlue,
        surface: bgSurface,
        error: coralRed,
        onPrimary: bgDeep,
        onSecondary: textPrimary,
        onSurface: textPrimary,
      ),
      cardTheme: CardThemeData(
        color: bgSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: borderGlow, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bgElevated,
        hintStyle: const TextStyle(color: textSecondary),
        labelStyle: const TextStyle(color: textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderGlow),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: borderGlow),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: cyanAccent, width: 1.5),
        ),
      ),
    );
  }
}
