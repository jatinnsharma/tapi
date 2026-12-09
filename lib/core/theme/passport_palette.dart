import 'package:flutter/material.dart';

/// Colours of the passport book and its stamps. They live in core (not in a
/// feature) because they are design tokens: paper, cover leather, gold foil
/// and the rubber-stamp inks.
abstract final class PassportPalette {
  /// Page paper.
  static const paper = Color(0xFFF6EEDC);

  /// Page edge and faint guilloche lines.
  static const paperEdge = Color(0xFFE2D3B0);

  /// The middle of a page, where the paper catches the light, and its
  /// shaded edges.
  static const paperLight = Color(0xFFFCF8EE);
  static const paperShade = Color(0xFFE6D6B4);

  /// Security print: guilloche lines, microprint and page headings.
  static const guillocheTeal = Color(0xFF3F8580);
  static const guillocheRose = Color(0xFFB0646F);
  static const guillocheBlue = Color(0xFF4F72A8);
  static const printInk = Color(0xFF6E5468);

  /// Coloured security fibres in the paper.
  static const fibreRed = Color(0xFFC23F36);
  static const fibreBlue = Color(0xFF2F57A6);

  /// Shadow in the binding, and the thread that sews the pages.
  static const spineShadow = Color(0xFF3B2F1A);
  static const thread = Color(0xFF8A7A5C);

  /// The holder's photo background.
  static const photo = Color(0xFFDCE3DE);

  /// The holographic laminate over the holder's page.
  static const holoTeal = Color(0xFF6FD3C7);
  static const holoRose = Color(0xFFF2A1C6);
  static const holoGold = Color(0xFFF5D76E);

  /// Cover leather, light and deep.
  static const cover = Color(0xFF184634);
  static const coverDeep = Color(0xFF0B2A1D);

  /// Light catching the leather grain, and the shadow under foil lettering.
  static const coverHighlight = Color(0xFF2F7656);
  static const foilShadow = Color(0xFF04140D);

  /// Gold foil: cover lettering and the Explorer visa border.
  static const gold = Color(0xFFC9A227);
  static const goldLight = Color(0xFFEBD27A);
  static const goldDeep = Color(0xFF8C6B12);
  static const goldGlint = Color(0xFFFFF4C8);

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
