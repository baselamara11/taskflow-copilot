import 'package:flutter/material.dart';

const Color brandColor = Color(0xFF2F5BD3);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: brandColor);
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Heebo', // bundled with the app, see pubspec.yaml
    colorScheme: scheme,
    scaffoldBackgroundColor: const Color(0xFFF6F7FB),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade300),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    // NFR-9: touch targets of at least 48dp.
    materialTapTargetSize: MaterialTapTargetSize.padded,
  );
}

/// Shared spacing helper.
const EdgeInsets screenPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 12);
