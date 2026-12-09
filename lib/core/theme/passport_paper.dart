import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'passport_palette.dart';

/// The materials of the passport book, drawn in code so they look like a
/// real passport: security paper, leather cover, gold foil, laminate and the
/// perforated passport number. They live in core because they are design
/// primitives, like [PassportPalette].

/// Corners of a page or the cover: square-ish at the spine (left), rounded
/// at the free edge, like a bound booklet.
const passportPageRadius = BorderRadius.horizontal(
  left: Radius.circular(4),
  right: Radius.circular(12),
);

Color _a(Color color, double alpha) => color.withValues(alpha: alpha);

/// Security paper: warm cream lit in the middle, a guilloche rosette and
/// wave bands, coloured fibres, grain, microprint, the binding's shadow and
/// the thread that sews the pages. [seed] gives every page its own fibres.
class PassportPaperPainter extends CustomPainter {
  const PassportPaperPainter({this.seed = 0, this.rosette = true});

  final int seed;

  /// The big guilloche flower in the middle; off where it would fight the
  /// content (the holder's page).
  final bool rosette;

  static const _micro = 'TABI EXPLORER PASSPORT • भारत • ';

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final random = math.Random(seed);
    final w = size.width;
    final h = size.height;

    // Paper, brighter where the light falls.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w * 0.55, h * 0.42),
          size.longestSide * 0.8,
          const [
            PassportPalette.paperLight,
            PassportPalette.paper,
            PassportPalette.paperShade,
          ],
          const [0, 0.55, 1],
        ),
    );

    if (rosette) _rosette(canvas, Offset(w * 0.52, h * 0.47), w, h);
    _waveBand(canvas, w, top: 30, phase: seed * 0.7);
    _waveBand(canvas, w, top: h - 70, phase: seed * 0.7 + 2);
    _fibres(canvas, random, w, h);
    _grain(canvas, random, w, h);
    _microprint(canvas, w, y: 12);
    _microprint(canvas, w, y: h - 17);

    // Shaded edges.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(w * 0.55, h * 0.45),
          size.longestSide * 0.72,
          [
            _a(PassportPalette.paperShade, 0),
            _a(PassportPalette.paperShade, 0.6),
          ],
          const [0.6, 1],
        ),
    );
    _binding(canvas, h);
  }

  /// Ellipses turned around a centre: the flower of fine lines printed on
  /// banknotes and passports.
  void _rosette(Canvas canvas, Offset centre, double w, double h) {
    final r = math.min(w, h) * 0.36;
    void ring(int count, double rx, double ry, Color color, double alpha) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.55
        ..color = _a(color, alpha);
      final oval = Rect.fromCenter(
        center: Offset.zero,
        width: rx * 2,
        height: ry * 2,
      );
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      for (var i = 0; i < count; i++) {
        canvas.drawOval(oval, paint);
        canvas.rotate(math.pi / count);
      }
      canvas.restore();
    }

    ring(44, r, r * 0.3, PassportPalette.guillocheTeal, 0.16);
    ring(32, r * 0.64, r * 0.2, PassportPalette.guillocheRose, 0.16);
    ring(24, r * 0.34, r * 0.12, PassportPalette.guillocheBlue, 0.16);
    final circle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = _a(PassportPalette.guillocheTeal, 0.14);
    canvas.drawCircle(centre, r * 1.04, circle);
    canvas.drawCircle(centre, r * 1.09, circle);
  }

  /// Two sets of fine waves crossing each other in a band.
  void _waveBand(
    Canvas canvas,
    double w, {
    required double top,
    required double phase,
  }) {
    void waves(Color color, double length, double amp, double shift) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..color = _a(color, 0.2);
      for (var k = 0; k < 8; k++) {
        final path = Path();
        final y0 = top + k * 4.5;
        for (var x = 0.0; x <= w; x += 3) {
          final y =
              y0 + amp * math.sin(x / length + k * 0.45 + phase + shift);
          if (x == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        canvas.drawPath(path, paint);
      }
    }

    waves(PassportPalette.guillocheRose, 16, 5, 0);
    waves(PassportPalette.guillocheBlue, 23, 6, 1.7);
  }

  /// Short curled threads of red and blue, scattered in the paper.
  void _fibres(Canvas canvas, math.Random random, double w, double h) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 70; i++) {
      final start = Offset(random.nextDouble() * w, random.nextDouble() * h);
      final angle = random.nextDouble() * math.pi * 2;
      final length = 4 + random.nextDouble() * 8;
      final end =
          start + Offset(math.cos(angle) * length, math.sin(angle) * length);
      final bend =
          Offset.lerp(start, end, 0.5)! +
          Offset(random.nextDouble() * 4 - 2, random.nextDouble() * 4 - 2);
      paint.color = _a(
        random.nextBool()
            ? PassportPalette.fibreRed
            : PassportPalette.fibreBlue,
        0.22 + random.nextDouble() * 0.22,
      );
      canvas.drawPath(
        Path()
          ..moveTo(start.dx, start.dy)
          ..quadraticBezierTo(bend.dx, bend.dy, end.dx, end.dy),
        paint,
      );
    }
  }

  /// Specks of tooth in the paper, dark and light.
  void _grain(Canvas canvas, math.Random random, double w, double h) {
    Float32List specks(int count) {
      final points = Float32List(count * 2);
      for (var i = 0; i < points.length; i += 2) {
        points[i] = random.nextDouble() * w;
        points[i + 1] = random.nextDouble() * h;
      }
      return points;
    }

    canvas.drawRawPoints(
      ui.PointMode.points,
      specks(2400),
      Paint()
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round
        ..color = _a(PassportPalette.spineShadow, 0.05),
    );
    canvas.drawRawPoints(
      ui.PointMode.points,
      specks(1400),
      Paint()
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round
        ..color = _a(PassportPalette.paperLight, 0.7),
    );
  }

  /// A line of words too small to read: from arm's length it's just a rule.
  void _microprint(Canvas canvas, double w, {required double y}) {
    final painter = TextPainter(
      text: TextSpan(
        text: _micro * 24,
        style: TextStyle(
          fontSize: 3.6,
          letterSpacing: 0.3,
          color: _a(PassportPalette.printInk, 0.55),
        ),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(22, y - 1, w - 34, 8));
    painter.paint(canvas, Offset(22, y));
    canvas.restore();
    painter.dispose();
  }

  /// The fold at the spine: shadow, stitch holes and thread.
  void _binding(Canvas canvas, double h) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, 26, h),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, const Offset(26, 0), [
          _a(PassportPalette.spineShadow, 0.24),
          _a(PassportPalette.spineShadow, 0),
        ]),
    );
    final hole = Paint()..color = _a(PassportPalette.spineShadow, 0.5);
    final thread = Paint()
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..color = _a(PassportPalette.thread, 0.8);
    const gap = 18.0;
    var i = 0;
    for (var y = 28.0; y + gap < h - 28; y += gap, i++) {
      if (i.isEven) {
        canvas.drawLine(Offset(7, y), Offset(7, y + gap), thread);
      }
      canvas.drawCircle(Offset(7, y), 1, hole);
    }
  }

  @override
  bool shouldRepaint(PassportPaperPainter old) =>
      old.seed != seed || old.rosette != rosette;
}

/// Pebbled leather: grain, a crease along the spine, a blind-debossed
/// border and darker corners.
class PassportCoverPainter extends CustomPainter {
  const PassportCoverPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final w = size.width;
    final h = size.height;
    final random = math.Random(7);

    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(w, h),
          const [
            PassportPalette.cover,
            PassportPalette.cover,
            PassportPalette.coverDeep,
          ],
          const [0, 0.35, 1],
        ),
    );

    // Pebble grain: a light speck where each bump catches the light and a
    // dark one in the hollow beside it.
    Float32List specks(int count, double dx, double dy) {
      final points = Float32List(count * 2);
      for (var i = 0; i < points.length; i += 2) {
        points[i] = random.nextDouble() * w + dx;
        points[i + 1] = random.nextDouble() * h + dy;
      }
      return points;
    }

    for (var pass = 0; pass < 2; pass++) {
      final seeds = specks(2600, 0, 0);
      canvas.drawRawPoints(
        ui.PointMode.points,
        seeds,
        Paint()
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..color = _a(PassportPalette.foilShadow, 0.28),
      );
      final lit = Float32List.fromList(seeds);
      for (var i = 0; i < lit.length; i++) {
        lit[i] -= 0.8;
      }
      canvas.drawRawPoints(
        ui.PointMode.points,
        lit,
        Paint()
          ..strokeWidth = 1.1
          ..strokeCap = StrokeCap.round
          ..color = _a(PassportPalette.coverHighlight, 0.35),
      );
    }

    // The spine: shadow and the crease where the cover folds.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, 22, h),
      Paint()
        ..shader = ui.Gradient.linear(Offset.zero, const Offset(22, 0), [
          _a(PassportPalette.foilShadow, 0.55),
          _a(PassportPalette.foilShadow, 0),
        ]),
    );
    canvas.drawLine(
      Offset(18, 0),
      Offset(18, h),
      Paint()
        ..strokeWidth = 1.2
        ..color = _a(PassportPalette.foilShadow, 0.45),
    );
    canvas.drawLine(
      Offset(19.5, 0),
      Offset(19.5, h),
      Paint()
        ..strokeWidth = 0.8
        ..color = _a(PassportPalette.coverHighlight, 0.3),
    );

    // Blind deboss: a pressed line, dark with a lit lip under it.
    final border = RRect.fromRectAndRadius(
      Rect.fromLTRB(32, 16, w - 16, h - 16),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      border.shift(const Offset(0.9, 0.9)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = _a(PassportPalette.coverHighlight, 0.35),
    );
    canvas.drawRRect(
      border,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = _a(PassportPalette.foilShadow, 0.6),
    );

    // Worn, darker corners.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          rect.center,
          size.longestSide * 0.7,
          [
            _a(PassportPalette.foilShadow, 0),
            _a(PassportPalette.foilShadow, 0.4),
          ],
          const [0.55, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(PassportCoverPainter old) => false;
}

/// Gold foil stamped into the cover: [child] (text, an icon, a painted
/// emblem) in a metallic gradient, pressed in with a dark lip under it.
/// [sheen] (0–1) is where the band of light sits across the foil; tilting
/// the phone moves it.
class GoldFoil extends StatelessWidget {
  const GoldFoil({super.key, required this.child, this.sheen = 0.5});

  final Widget child;
  final double sheen;

  @override
  Widget build(BuildContext context) {
    final centre = -0.25 + sheen.clamp(0.0, 1.0) * 1.5;
    double stop(double value) => value.clamp(0.0, 1.0);
    return Stack(
      children: [
        ExcludeSemantics(
          child: Transform.translate(
            offset: const Offset(0, 1.3),
            child: ColorFiltered(
              colorFilter: const ColorFilter.mode(
                PassportPalette.foilShadow,
                BlendMode.srcIn,
              ),
              child: child,
            ),
          ),
        ),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: const [
              PassportPalette.goldDeep,
              PassportPalette.gold,
              PassportPalette.goldGlint,
              PassportPalette.gold,
              PassportPalette.goldDeep,
            ],
            stops: [
              0,
              stop(centre - 0.22),
              stop(centre),
              stop(centre + 0.22),
              1,
            ],
          ).createShader(bounds),
          child: child,
        ),
      ],
    );
  }
}

/// Tabi's own seal for the cover: a compass rose in a ring of rays. Paint
/// it inside [GoldFoil].
class PassportEmblemPainter extends CustomPainter {
  const PassportEmblemPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final paint = Paint()
      ..color = PassportPalette.gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.035;
    canvas.drawCircle(c, r * 0.97, paint);
    canvas.drawCircle(c, r * 0.8, paint..strokeWidth = r * 0.025);

    final ray = Paint()
      ..color = PassportPalette.gold
      ..strokeWidth = r * 0.014;
    for (var i = 0; i < 72; i++) {
      final angle = i * math.pi * 2 / 72;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        c + direction * r * 0.84,
        c + direction * r * (i.isEven ? 0.93 : 0.89),
        ray,
      );
    }

    // Eight-pointed compass star: long points north, east, south, west.
    final star = Path();
    for (var k = 0; k < 16; k++) {
      final angle = -math.pi / 2 + k * math.pi / 8;
      final radius = k.isOdd
          ? r * 0.12
          : (k % 4 == 0 ? r * 0.7 : r * 0.38);
      final point = c + Offset(math.cos(angle), math.sin(angle)) * radius;
      if (k == 0) {
        star.moveTo(point.dx, point.dy);
      } else {
        star.lineTo(point.dx, point.dy);
      }
    }
    star.close();
    canvas.drawPath(star, Paint()..color = PassportPalette.gold);
    canvas.drawCircle(
      c,
      r * 0.07,
      Paint()..color = PassportPalette.coverDeep,
    );
  }

  @override
  bool shouldRepaint(PassportEmblemPainter old) => false;
}

/// The e-passport sign: a chip inside (a circle between two lines in a
/// rectangle). Paint it inside [GoldFoil].
class EPassportChipPainter extends CustomPainter {
  const EPassportChipPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = PassportPalette.gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.height * 0.07;
    final inset = paint.strokeWidth / 2;
    final rect = Rect.fromLTRB(
      inset,
      inset,
      size.width - inset,
      size.height - inset,
    );
    canvas.drawRect(rect, paint);
    final radius = size.height * 0.2;
    final centre = rect.center;
    canvas.drawCircle(centre, radius, paint);
    canvas.drawLine(
      Offset(rect.left, centre.dy - radius),
      Offset(rect.right, centre.dy - radius),
      paint,
    );
    canvas.drawLine(
      Offset(rect.left, centre.dy + radius),
      Offset(rect.right, centre.dy + radius),
      paint,
    );
  }

  @override
  bool shouldRepaint(EPassportChipPainter old) => false;
}

/// The holographic laminate over the holder's page: soft bands of colour
/// and a faint repeated seal.
class PassportLaminatePainter extends CustomPainter {
  const PassportLaminatePainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    Color clear(Color color) => _a(color, 0);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(size.width, size.height),
          [
            clear(PassportPalette.holoTeal),
            _a(PassportPalette.holoTeal, 0.12),
            clear(PassportPalette.holoTeal),
            _a(PassportPalette.holoRose, 0.12),
            clear(PassportPalette.holoRose),
            _a(PassportPalette.holoGold, 0.14),
            clear(PassportPalette.holoGold),
          ],
          const [0, 0.18, 0.32, 0.5, 0.64, 0.82, 1],
        ),
    );
    final seal = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = _a(PassportPalette.guillocheTeal, 0.12);
    const step = 48.0;
    var row = 0;
    for (var y = step / 2; y < size.height; y += step, row++) {
      for (var x = row.isEven ? step / 2 : step; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 9, seal);
        canvas.drawCircle(Offset(x, y), 5, seal);
      }
    }
  }

  @override
  bool shouldRepaint(PassportLaminatePainter old) => false;
}

/// The passport number punched through the page as rows of tiny holes,
/// like the laser-perforated number on every page of a real passport.
/// Reads left to right; wrap in a [RotatedBox] to run it down the edge.
class PerforatedNumber extends StatelessWidget {
  const PerforatedNumber(this.number, {super.key, this.pitch = 2.6});

  final String number;

  /// Distance between hole centres.
  final double pitch;

  @override
  Widget build(BuildContext context) {
    final glyphs = number.toUpperCase().split('').where(_font.containsKey);
    final count = glyphs.length;
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(
          count == 0 ? 0 : (count * 6 - 1) * pitch,
          7 * pitch,
        ),
        painter: _PerforationPainter(glyphs.join(), pitch),
      ),
    );
  }
}

class _PerforationPainter extends CustomPainter {
  const _PerforationPainter(this.glyphs, this.pitch);

  final String glyphs;
  final double pitch;

  @override
  void paint(Canvas canvas, Size size) {
    final hole = Paint()..color = _a(PassportPalette.spineShadow, 0.42);
    final lip = Paint()..color = _a(PassportPalette.paperLight, 0.9);
    final radius = pitch * 0.34;
    for (var g = 0; g < glyphs.length; g++) {
      final rows = _font[glyphs[g]]!;
      for (var y = 0; y < rows.length; y++) {
        for (var x = 0; x < rows[y].length; x++) {
          if (rows[y][x] != '1') continue;
          final centre = Offset(
            (g * 6 + x) * pitch + pitch / 2,
            y * pitch + pitch / 2,
          );
          canvas.drawCircle(centre, radius, hole);
          canvas.drawCircle(
            centre + Offset(radius * 0.45, radius * 0.45),
            radius * 0.4,
            lip,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PerforationPainter old) =>
      old.glyphs != glyphs || old.pitch != pitch;
}

/// 5 × 7 dot font for the perforated number.
const _font = {
  '0': ['01110', '10001', '10011', '10101', '11001', '10001', '01110'],
  '1': ['00100', '01100', '00100', '00100', '00100', '00100', '01110'],
  '2': ['01110', '10001', '00001', '00010', '00100', '01000', '11111'],
  '3': ['11110', '00001', '00001', '01110', '00001', '00001', '11110'],
  '4': ['00010', '00110', '01010', '10010', '11111', '00010', '00010'],
  '5': ['11111', '10000', '11110', '00001', '00001', '10001', '01110'],
  '6': ['00110', '01000', '10000', '11110', '10001', '10001', '01110'],
  '7': ['11111', '00001', '00010', '00100', '01000', '01000', '01000'],
  '8': ['01110', '10001', '10001', '01110', '10001', '10001', '01110'],
  '9': ['01110', '10001', '10001', '01111', '00001', '00010', '01100'],
  'T': ['11111', '00100', '00100', '00100', '00100', '00100', '00100'],
};
