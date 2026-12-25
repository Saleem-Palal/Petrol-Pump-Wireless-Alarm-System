import 'package:flutter/material.dart';

/// The colors from the design.
class AppColors {
  AppColors._();

  static const Color background = Color(0xFFF3F4F6);
  static const Color card = Colors.white;
  static const Color ink = Color(0xFF111418);
  static const Color muted = Color(0xFF6B7280);
  static const Color orange = Color(0xFFF05A1A);
  static const Color orangeSoft = Color(0xFFFFF1EB);
  static const Color line = Color(0xFFE5E7EB);
  static const Color red = Color(0xFFDC2626);
  static const Color green = Color(0xFF059669);
  static const Color greenDot = Color(0xFF10B981);
  static const Color greenSoft = Color(0xFFECFDF5);
  static const Color blue = Color(0xFF3B82F6);
  static const Color grey = Color(0xFF94A3B8);
}

/// Sets the shared look of buttons and text boxes.
ThemeData buildAppTheme() {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.orange,
      primary: AppColors.orange,
      surface: AppColors.card,
      onSurface: AppColors.ink,
    ),
    scaffoldBackgroundColor: AppColors.background,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.background,
      isDense: true,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.line),
      ),
    ),
  );
}

class AppText {
  AppText._();

  static const TextStyle title = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: AppColors.ink,
  );
  static const TextStyle body = TextStyle(fontSize: 13, color: AppColors.ink);
  static const TextStyle small = TextStyle(
    fontSize: 12,
    color: AppColors.muted,
  );
}
