import 'package:flutter/material.dart';

/// Colours of the passport book and its stamps. They live in core (not in a
/// feature) because they are design tokens: paper, cover leather, gold foil
/// and the rubber-stamp inks.
abstract final class PassportPalette {
  /// Page paper.
  static const paper = Color(0xFFF6EEDC);

  /// Page edge and faint guilloche lines.
  static const paperEdge = Color(0xFFE2D3B0);

  /// Cover leather, light and deep.
  static const cover = Color(0xFF184634);
  static const coverDeep = Color(0xFF0B2A1D);

  /// Gold foil: cover lettering and the Explorer visa border.
  static const gold = Color(0xFFC9A227);
  static const goldLight = Color(0xFFEBD27A);

  // Rubber-stamp inks.
  static const inkMaroon = Color(0xFF8E2C2C);
  static const inkSaffron = Color(0xFFB8560F);
  static const inkTeal = Color(0xFF1F5F7A);
  static const inkSea = Color(0xFF0E6E8C);
  static const inkForest = Color(0xFF2E6B3A);
  static const inkRust = Color(0xFFA6431B);
  static const inkIndigo = Color(0xFF3A3F8F);
  static const inkPlum = Color(0xFF6B2D5C);
}
