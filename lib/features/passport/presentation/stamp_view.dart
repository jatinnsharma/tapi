import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/passport_palette.dart';
import '../domain/passport_event.dart';
import '../domain/passport_spot.dart';
import '../domain/passport_stamp.dart';

enum StampShape { circle, rectangle, triangle }

/// Ink, symbol and shape of a city stamp, from the kind of city.
({Color ink, IconData icon, StampShape shape}) cityStampStyle(
  String category,
) => switch (category) {
  'heritage' => (
    ink: PassportPalette.inkMaroon,
    icon: Icons.account_balance,
    shape: StampShape.rectangle,
  ),
  'spiritual' => (
    ink: PassportPalette.inkSaffron,
    icon: Icons.temple_hindu,
    shape: StampShape.circle,
  ),
  'hill_station' => (
    ink: PassportPalette.inkTeal,
    icon: Icons.landscape,
    shape: StampShape.triangle,
  ),
  'beach' || 'coastal' => (
    ink: PassportPalette.inkSea,
    icon: Icons.sailing,
    shape: StampShape.circle,
  ),
  'nature' => (
    ink: PassportPalette.inkForest,
    icon: Icons.forest,
    shape: StampShape.triangle,
  ),
  'adventure' => (
    ink: PassportPalette.inkRust,
    icon: Icons.hiking,
    shape: StampShape.triangle,
  ),
  _ => (
    ink: PassportPalette.inkIndigo,
    icon: Icons.location_city,
    shape: StampShape.rectangle,
  ),
};

/// Ink, symbol and shape of a spot's seal, from the kind of spot.
({Color ink, IconData icon, StampShape shape}) spotSealStyle(String kind) =>
    switch (kind) {
      'ghat' => (
        ink: PassportPalette.inkSea,
        icon: Icons.water,
        shape: StampShape.circle,
      ),
      'temple' => (
        ink: PassportPalette.inkSaffron,
        icon: Icons.temple_hindu,
        shape: StampShape.triangle,
      ),
      'fort' => (
        ink: PassportPalette.inkMaroon,
        icon: Icons.fort,
        shape: StampShape.rectangle,
      ),
      'palace' => (
        ink: PassportPalette.inkPlum,
        icon: Icons.castle,
        shape: StampShape.rectangle,
      ),
      'tomb' => (
        ink: PassportPalette.inkIndigo,
        icon: Icons.account_balance,
        shape: StampShape.circle,
      ),
      'garden' => (
        ink: PassportPalette.inkForest,
        icon: Icons.park,
        shape: StampShape.circle,
      ),
      'observatory' => (
        ink: PassportPalette.inkRust,
        icon: Icons.wb_sunny_outlined,
        shape: StampShape.circle,
      ),
      'village' => (
        ink: PassportPalette.inkTeal,
        icon: Icons.cottage,
        shape: StampShape.triangle,
      ),
      'lake' => (
        ink: PassportPalette.inkSea,
        icon: Icons.water_drop,
        shape: StampShape.circle,
      ),
      _ => (
        ink: PassportPalette.inkIndigo,
        icon: Icons.place,
        shape: StampShape.circle,
      ),
    };

/// Ink and symbol of an event stamp, from the kind of event.
({Color ink, IconData icon}) eventSealStyle(String kind) => switch (kind) {
  'fair' => (ink: PassportPalette.inkPlum, icon: Icons.storefront),
  'kite' => (ink: PassportPalette.inkRust, icon: Icons.air),
  'snow' => (ink: PassportPalette.inkTeal, icon: Icons.ac_unit),
  _ => (ink: PassportPalette.inkSaffron, icon: Icons.celebration),
};

/// "★ RARE", "★★ LEGENDARY", or null for common stamps.
String? rarityMark(StampRarity rarity) => switch (rarity) {
  StampRarity.common => null,
  StampRarity.rare => '★ RARE',
  StampRarity.legendary => '★★ LEGENDARY',
};

/// A city's main visa stamp: state, symbol, city, entry date, visa and
/// serial. Gold-bordered once it is an Explorer visa.
class StampView extends StatelessWidget {
  const StampView({super.key, required this.stamp, this.size = 150});

  final PassportStamp stamp;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = cityStampStyle(stamp.city.category);
    final rarity = rarityMark(stamp.rarity);
    return StampMark(
      seed: stamp.city.id,
      ink: style.ink,
      shape: style.shape,
      icon: style.icon,
      size: size,
      gold: stamp.isExplorer,
      topLine: rarity == null
          ? stamp.city.state.toUpperCase()
          : '$rarity · ${stamp.city.state.toUpperCase()}',
      title: stamp.city.name.toUpperCase(),
      dateLine: DateFormat('d MMM yyyy').format(stamp.earnedAt).toUpperCase(),
      footer: '${stamp.visaType.stampWord} · ${stamp.serialLabel}',
      semanticLabel:
          '${stamp.city.name} ${stamp.visaType.label}, ${stamp.serialLabel}, '
          'entered ${DateFormat.yMMMd().format(stamp.earnedAt)}',
    );
  }
}

/// A spot's small seal. Collected: inked with its date. Not yet: a faded
/// dotted outline with the name, to send the user exploring.
class SpotSealView extends StatelessWidget {
  const SpotSealView({
    super.key,
    required this.spot,
    this.stamp,
    this.size = 72,
  });

  final PassportSpot spot;
  final SpotStamp? stamp;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = spotSealStyle(spot.kind);
    final earned = stamp;
    return StampMark(
      seed: spot.id,
      ink: style.ink,
      shape: style.shape,
      icon: style.icon,
      size: size,
      faded: earned == null,
      topLine: rarityMark(spot.rarity),
      title: spot.name.toUpperCase(),
      dateLine: earned == null
          ? null
          : DateFormat('d MMM yy').format(earned.earnedAt).toUpperCase(),
      footer: earned?.method.mark,
      semanticLabel: earned == null
          ? '${spot.name}, not visited yet'
          : '${spot.name} stamp, '
                '${DateFormat.yMMMd().format(earned.earnedAt)}',
    );
  }
}

/// A seasonal or festival stamp: a gold-edged rectangle with the event,
/// its city and the day it was earned.
class EventSealView extends StatelessWidget {
  const EventSealView({super.key, required this.stamp, this.size = 96});

  final EventStamp stamp;
  final double size;

  @override
  Widget build(BuildContext context) {
    final event = stamp.event;
    final style = eventSealStyle(event.kind);
    return StampMark(
      seed: event.id,
      ink: style.ink,
      shape: StampShape.rectangle,
      icon: style.icon,
      size: size,
      gold: event.rarity == StampRarity.legendary,
      topLine: rarityMark(event.rarity),
      title: event.name.toUpperCase(),
      dateLine: DateFormat('d MMM yyyy').format(stamp.earnedAt).toUpperCase(),
      semanticLabel:
          '${event.name} stamp, '
          '${DateFormat.yMMMd().format(stamp.earnedAt)}',
    );
  }
}

/// A hand-stamped rubber stamp in any shape: slightly tilted, ink bled
/// into the paper, a little worn. [gold] adds the Explorer border; [faded]
/// draws only a dotted outline (not stamped yet).
class StampMark extends StatelessWidget {
  const StampMark({
    super.key,
    required this.seed,
    required this.ink,
    required this.shape,
    required this.icon,
    required this.title,
    this.topLine,
    this.dateLine,
    this.footer,
    this.size = 150,
    this.gold = false,
    this.faded = false,
    this.semanticLabel,
  });

  /// Same seed, same tilt and wear, on every run.
  final String seed;
  final Color ink;
  final StampShape shape;
  final IconData icon;
  final String title;
  final String? topLine;
  final String? dateLine;
  final String? footer;
  final double size;
  final bool gold;
  final bool faded;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final color = faded ? ink.withValues(alpha: 0.4) : ink;
    final text = Theme.of(context).textTheme;
    final small = (text.labelSmall ?? const TextStyle()).copyWith(
      color: color,
      fontWeight: FontWeight.w800,
      letterSpacing: 1,
      height: 1.1,
    );
    final big = (text.titleMedium ?? const TextStyle()).copyWith(
      color: color,
      fontWeight: FontWeight.w900,
      height: 1.05,
    );
    final height = shape == StampShape.rectangle ? size * 0.78 : size;
    final tilt = stableTiltDegrees(seed) * math.pi / 180;

    final content = FittedBox(
      child: SizedBox(
        width: 120,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (topLine case final line?)
              Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: small,
              ),
            Icon(icon, color: color, size: 28),
            Text(
              title,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: big,
            ),
            if (dateLine case final line?) ...[
              const SizedBox(height: 2),
              Text(line, style: small),
            ],
            if (footer case final line?)
              Text(
                line,
                maxLines: 1,
                style: small.copyWith(color: color.withValues(alpha: 0.85)),
              ),
          ],
        ),
      ),
    );

    return Semantics(
      label: semanticLabel ?? title,
      child: ExcludeSemantics(
        child: Transform.rotate(
          angle: faded ? 0 : tilt,
          child: SizedBox(
            width: size,
            height: height,
            child: CustomPaint(
              painter: _StampFramePainter(
                ink: ink,
                shape: shape,
                gold: gold,
                faded: faded,
              ),
              foregroundPainter: faded
                  ? null
                  : _StampWearPainter(shape: shape, seed: stableSeed(seed)),
              child: Padding(
                padding: _contentPadding(shape, size, height),
                child: Center(child: content),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

EdgeInsets _contentPadding(StampShape shape, double width, double height) =>
    switch (shape) {
      StampShape.circle => EdgeInsets.all(width * 0.19),
      StampShape.rectangle => EdgeInsets.symmetric(
        horizontal: width * 0.1,
        vertical: height * 0.12,
      ),
      // The text sits in the wide lower part of the triangle.
      StampShape.triangle => EdgeInsets.fromLTRB(
        width * 0.25,
        height * 0.4,
        width * 0.25,
        height * 0.1,
      ),
    };

/// -6° to +6°, the same for a seed on every run (unlike `String.hashCode`,
/// which may change between runs).
int stableTiltDegrees(String seed) => stableSeed(seed) % 13 - 6;

int stableSeed(String seed) =>
    seed.codeUnits.fold<int>(0, (sum, c) => (sum * 31 + c) % 9973);

/// The stamp's outline, [inset] in from the edges of [size].
Path stampPath(StampShape shape, Size size, double inset) {
  final path = Path();
  switch (shape) {
    case StampShape.circle:
      path.addOval(
        Rect.fromCircle(
          center: size.center(Offset.zero),
          radius: size.shortestSide / 2 - inset,
        ),
      );
    case StampShape.rectangle:
      path.addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(inset),
          Radius.circular(size.shortestSide * 0.08),
        ),
      );
    case StampShape.triangle:
      // Scale the triangle about its incentre, so every side moves in by
      // exactly [inset].
      final w = size.width;
      final h = size.height;
      final leg = math.sqrt(w * w / 4 + h * h);
      final inradius = w * h / (w + 2 * leg);
      final centre = Offset(w / 2, h - inradius);
      final scale = math.max(0.0, (inradius - inset) / inradius);
      final top = centre + (Offset(w / 2, 0) - centre) * scale;
      final right = centre + (Offset(w, h) - centre) * scale;
      final left = centre + (Offset(0, h) - centre) * scale;
      path
        ..moveTo(top.dx, top.dy)
        ..lineTo(right.dx, right.dy)
        ..lineTo(left.dx, left.dy)
        ..close();
  }
  return path;
}

/// Outline, ink bleed, wash and a dotted inner line; gold foil around an
/// Explorer visa; only a dotted outline when [faded].
class _StampFramePainter extends CustomPainter {
  _StampFramePainter({
    required this.ink,
    required this.shape,
    required this.gold,
    required this.faded,
  });

  final Color ink;
  final StampShape shape;
  final bool gold;
  final bool faded;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final stroke = r * 0.05;

    if (faded) {
      _dotted(
        canvas,
        stampPath(shape, size, stroke),
        ink.withValues(alpha: 0.45),
        spacing: r * 0.12,
        dot: r * 0.03,
      );
      return;
    }

    if (gold) {
      final foil = stampPath(shape, size, stroke * 0.8);
      canvas.drawPath(
        foil,
        Paint()
          ..color = PassportPalette.gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke * 1.6,
      );
      canvas.drawPath(
        foil,
        Paint()
          ..color = PassportPalette.goldLight
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke * 0.4,
      );
    }

    final outerInset = gold ? stroke * 3 : stroke;
    final outer = stampPath(shape, size, outerInset);
    canvas.drawPath(outer, Paint()..color = ink.withValues(alpha: 0.06));
    // Bleed: a soft halo where the ink soaked into the paper.
    canvas.drawPath(
      outer,
      Paint()
        ..color = ink.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke * 1.9
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, stroke * 0.7),
    );
    canvas.drawPath(
      outer,
      Paint()
        ..color = ink.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    _dotted(
      canvas,
      stampPath(shape, size, outerInset + r * 0.12),
      ink.withValues(alpha: 0.75),
      spacing: r * 0.075,
      dot: r * 0.018,
    );
  }

  void _dotted(
    Canvas canvas,
    Path path,
    Color color, {
    required double spacing,
    required double dot,
  }) {
    final paint = Paint()..color = color;
    for (final ui.PathMetric metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += spacing) {
        final tangent = metric.getTangentForOffset(d);
        if (tangent != null) canvas.drawCircle(tangent.position, dot, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_StampFramePainter old) =>
      old.ink != ink ||
      old.shape != shape ||
      old.gold != gold ||
      old.faded != faded;
}

/// Specks of paper showing through, as on a real rubber stamp: drawn over
/// the ink, the same for a stamp every time.
class _StampWearPainter extends CustomPainter {
  _StampWearPainter({required this.shape, required this.seed});

  final StampShape shape;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    final r = size.shortestSide / 2;
    final paint = Paint()..color = PassportPalette.paper.withValues(alpha: 0.6);
    canvas.save();
    canvas.clipPath(stampPath(shape, size, 0));
    for (var i = 0; i < 46; i++) {
      canvas.drawCircle(
        Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
        ),
        r * (0.008 + random.nextDouble() * 0.022),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StampWearPainter old) =>
      old.seed != seed || old.shape != shape;
}
