import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/cached_photo.dart';
import 'app_theme.dart';
import 'components.dart';
import 'glass.dart';

// Pictures: the photo behind a card, the photo-led hero card, and the drawn
// hills used where there is no photo (empty screens, first run).

/// A photo that fills its box. Until it arrives (or when there is none) the
/// box shows a green hillside, never a blank or a broken-image mark.
class AppPhoto extends StatelessWidget {
  const AppPhoto(
    this.url, {
    super.key,
    this.gradient = AppTheme.heroGradient,
    this.alignment = Alignment.center,
    this.whole = false,
  });

  final String? url;
  final List<Color> gradient;
  final Alignment alignment;

  /// The whole photo on a plain dark page (full screen), not cut to fill.
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final link = url;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!whole) ...[
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradient,
              ),
            ),
          ),
          const CustomPaint(painter: MountainPainter()),
        ],
        if (link != null && link.isNotEmpty)
          Image(
            image: photoProvider(link),
            fit: whole ? BoxFit.contain : BoxFit.cover,
            alignment: alignment,
            excludeFromSemantics: true,
            gaplessPlayback: true,
            frameBuilder: (_, child, frame, loadedNow) => loadedNow || still
                ? child
                : AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: AppMotion.slow,
                    curve: AppMotion.curve,
                    child: child,
                  ),
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
      ],
    );
  }
}

/// Darkens a photo towards the bottom so the name there stays readable, and
/// a little at the top for the labels.
class PhotoScrim extends StatelessWidget {
  const PhotoScrim({super.key});

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x40061A12), Color(0x1A061A12), Color(0xD9061A12)],
        stops: [0, 0.35, 1],
      ),
    ),
  );
}

/// A photo with white words on its lower part. The words sit on a fade as
/// tall as they are, so they read on a bright sky too, and the photo above
/// them stays clear. [credit] names the photographer, as the pictures'
/// licences ask.
class PhotoHeader extends StatelessWidget {
  const PhotoHeader({
    super.key,
    required this.child,
    this.photoUrl,
    this.credit,
    this.topSpace = 64,
    this.padding = const EdgeInsets.fromLTRB(16, 28, 16, 16),
    this.topLeft,
    this.topRight,
  });

  final Widget child;
  final String? photoUrl;
  final String? credit;

  /// Clear photo above the words.
  final double topSpace;
  final EdgeInsets padding;

  /// A label or a button in a corner ([topRight] takes the credit's place).
  final Widget? topLeft;
  final Widget? topRight;

  @override
  Widget build(BuildContext context) {
    final corner = topRight ?? (credit == null ? null : PhotoCredit(credit!));
    return Stack(
      children: [
        Positioned.fill(child: AppPhoto(photoUrl)),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: topSpace),
            DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x00061A12),
                    Color(0x9E061A12),
                    Color(0xE0061A12),
                  ],
                  stops: [0, 0.3, 1],
                ),
              ),
              child: Padding(
                padding: padding,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: Colors.white),
                  child: child,
                ),
              ),
            ),
          ],
        ),
        if (topLeft != null) Positioned(left: 12, top: 12, child: topLeft!),
        if (corner != null)
          Positioned(
            right: topRight == null ? 12 : 4,
            top: topRight == null ? 12 : 4,
            child: corner,
          ),
      ],
    );
  }
}

/// A page's photo that folds into a plain bar with the page's name as it's
/// scrolled, so the name reads at every height.
class PhotoSliverBar extends StatelessWidget {
  const PhotoSliverBar({
    super.key,
    required this.title,
    this.line,
    this.photoUrl,
    this.credit,
    this.label,
    this.height = 300,
    this.leading,
    this.actions = const [],
  });

  final String title;
  final String? line;
  final String? photoUrl;
  final String? credit;

  /// A [PhotoLabel] over the name.
  final Widget? label;

  /// Open, without the phone's own status bar.
  final double height;
  final Widget? leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return SliverAppBar(
      pinned: true,
      expandedHeight: height,
      leading: leading,
      actions: actions,
      backgroundColor: colors.bg,
      surfaceTintColor: Colors.transparent,
      flexibleSpace: LayoutBuilder(
        builder: (context, box) {
          // 1 fully open, 0 folded.
          final open =
              ((box.maxHeight - top - kToolbarHeight) /
                      (height - kToolbarHeight))
                  .clamp(0.0, 1.0);
          final words = ((open - 0.3) / 0.5).clamp(0.0, 1.0);
          final folded = ((0.25 - open) / 0.25).clamp(0.0, 1.0);
          return AnnotatedRegion<SystemUiOverlayStyle>(
            // White time and battery on the photo, dark ones once folded.
            value: statusBarStyle(
              open > 0.2 ? Brightness.dark : Theme.of(context).brightness,
            ),
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (open > 0)
                    Opacity(
                      opacity: (open * 4).clamp(0.0, 1.0),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          AppPhoto(photoUrl),
                          const PhotoScrim(),
                          Align(
                            alignment: Alignment.topCenter,
                            child: Container(
                              height: top + 24,
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0x73061A12),
                                    Color(0x00061A12),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (words > 0)
                    Positioned(
                      left: 20,
                      right: 20,
                      bottom: 16,
                      child: Opacity(
                        opacity: words,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (label != null) ...[
                              label!,
                              const SizedBox(height: 8),
                            ],
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: text.headlineLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (line != null)
                              Text(
                                line!,
                                style: text.bodyLarge?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                            if (credit != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Photo: $credit',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodySmall?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  if (folded > 0)
                    Positioned(
                      left: leading == null ? 20 : 64,
                      right: 12 + 48.0 * actions.length,
                      top: top,
                      height: kToolbarHeight,
                      child: Opacity(
                        opacity: folded,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleLarge,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A round button on a photo, with a name for screen readers and a
/// finger-sized target.
class PhotoIconButton extends StatelessWidget {
  const PhotoIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: PhotoButtonFace(icon),
  );
}

/// The key message of a screen on a photo: "Plan a trip", a place, you.
class PhotoHero extends StatelessWidget {
  const PhotoHero({
    super.key,
    required this.child,
    this.photoUrl,
    this.credit,
    this.topSpace = 64,
    this.padding = const EdgeInsets.fromLTRB(20, 32, 20, 20),
    this.topLeft,
    this.onTap,
  });

  final Widget child;
  final String? photoUrl;
  final String? credit;
  final double topSpace;
  final EdgeInsets padding;
  final Widget? topLeft;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(AppRadius.lg);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: AppElevation.level1,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: GestureDetector(
          onTap: onTap,
          child: PhotoHeader(
            photoUrl: photoUrl,
            credit: credit,
            topSpace: topSpace,
            padding: padding,
            topLeft: topLeft,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// A small dark label on a photo; amber when it's a [warning].
class PhotoLabel extends StatelessWidget {
  const PhotoLabel(this.label, {super.key, this.icon, this.warning = false});

  final String label;
  final IconData? icon;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ink = warning ? colors.warning : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: warning ? colors.warningContainer : const Color(0x99061A12),
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: ink),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// The face of a round button on a photo: put it in an IconButton or a menu
/// button, which give it a finger-sized target.
class PhotoButtonFace extends StatelessWidget {
  const PhotoButtonFace(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: const BoxDecoration(
      color: Color(0x99061A12),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, color: Colors.white, size: 20),
  );
}

/// "© Name · CC BY-SA 4.0" in a corner of a photo.
class PhotoCredit extends StatelessWidget {
  const PhotoCredit(this.by, {super.key});

  final String by;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 190),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0x80061A12),
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Text(
          '© $by',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Colors.white, fontWeight: FontWeight.w400),
        ),
      ),
    ),
  );
}

/// A small drawn landscape with [icon] on a badge: the picture of a screen
/// that has nothing to show yet.
class SceneryBadge extends StatelessWidget {
  const SceneryBadge({
    super.key,
    required this.icon,
    this.feature = FeatureTint.plan,
    this.width = 220,
    this.height = 124,
  });

  final IconData icon;
  final FeatureTint feature;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final tint = colors.tint(feature);
    final badge = height < 110 ? height * 0.54 : 60.0;
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: SceneryPainter(
                  sky: tint.bg,
                  hills: tint.fg,
                  sun: colors.reward,
                ),
              ),
            ),
            Container(
              width: badge,
              height: badge,
              decoration: BoxDecoration(
                color: colors.surface,
                shape: BoxShape.circle,
                boxShadow: AppElevation.level1,
              ),
              child: Icon(icon, size: badge * 0.47, color: tint.fg),
            ),
          ],
        ),
      ),
    );
  }
}

/// A soft hill landscape: sky, sun, two rows of hills and a winding path.
class SceneryPainter extends CustomPainter {
  const SceneryPainter({
    required this.sky,
    required this.hills,
    required this.sun,
  });

  final Color sky;
  final Color hills;
  final Color sun;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(h * 0.28)),
      )
      ..drawRect(Offset.zero & size, Paint()..color = sky)
      ..drawCircle(
        Offset(w * 0.78, h * 0.3),
        h * 0.13,
        Paint()..color = sun.withValues(alpha: 0.75),
      );

    final back = Path()
      ..moveTo(0, h * 0.72)
      ..quadraticBezierTo(w * 0.16, h * 0.36, w * 0.34, h * 0.62)
      ..quadraticBezierTo(w * 0.52, h * 0.3, w * 0.72, h * 0.6)
      ..quadraticBezierTo(w * 0.88, h * 0.46, w, h * 0.64)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(back, Paint()..color = hills.withValues(alpha: 0.16));

    final front = Path()
      ..moveTo(0, h * 0.86)
      ..quadraticBezierTo(w * 0.26, h * 0.6, w * 0.52, h * 0.82)
      ..quadraticBezierTo(w * 0.78, h * 0.64, w, h * 0.84)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(front, Paint()..color = hills.withValues(alpha: 0.26));

    // The path, as a dashed line towards the hills.
    final trail = Path()
      ..moveTo(w * 0.12, h)
      ..cubicTo(w * 0.24, h * 0.8, w * 0.3, h * 0.94, w * 0.4, h * 0.78);
    final dash = Paint()
      ..color = hills.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4;
    for (final part in trail.computeMetrics()) {
      for (var at = 0.0; at < part.length; at += 9) {
        canvas.drawPath(part.extractPath(at, at + 4), dash);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SceneryPainter old) =>
      old.sky != sky || old.hills != hills || old.sun != sun;
}

/// An icon in its feature's colour, on a soft rounded square.
class FeatureIcon extends StatelessWidget {
  const FeatureIcon({
    super.key,
    required this.icon,
    required this.feature,
    this.size = 48,
  });

  final IconData icon;
  final FeatureTint feature;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = AppColors.of(context).tint(feature);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.bg,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, size: size * 0.5, color: tint.fg),
    );
  }
}

/// What can be done with a place or a trip, side by side: coloured icons with
/// their names under them.
class FeatureActions extends StatelessWidget {
  const FeatureActions({super.key, required this.actions});

  final List<FeatureAction> actions;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final a in actions)
        Expanded(
          child: Semantics(
            button: true,
            label: a.label,
            excludeSemantics: true,
            onTap: a.onTap,
            child: InkWell(
              onTap: a.onTap,
              borderRadius: AppRadius.card,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
                child: Column(
                  children: [
                    FeatureIcon(icon: a.icon, feature: a.feature, size: 52),
                    const SizedBox(height: 6),
                    Text(
                      a.label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(height: 1.2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

typedef FeatureAction = ({
  IconData icon,
  String label,
  FeatureTint feature,
  VoidCallback onTap,
});

/// A photo with a name on it and labels in its corner: a city, a place, a
/// trip.
class PhotoCard extends StatelessWidget {
  const PhotoCard({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.badge,
    this.warning,
    this.photoUrl,
    this.width = 170,
    this.height,
  });

  final String title;
  final String? subtitle;
  final String? badge;

  /// What to know before going ("Closed in Dec"), in amber.
  final String? warning;
  final String? photoUrl;
  final VoidCallback onTap;
  final double width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final shape = BorderRadius.circular(AppRadius.lg);
    return Semantics(
      button: true,
      label: [title, ?subtitle, ?badge, ?warning].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: PressableScale(
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: shape,
            boxShadow: AppElevation.card,
          ),
          child: ClipRRect(
            borderRadius: shape,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AppPhoto(photoUrl),
                const PhotoScrim(),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.92),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  right: 10,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (badge != null) PhotoLabel(badge!),
                      if (badge != null && warning != null)
                        const SizedBox(height: 6),
                      if (warning != null) PhotoLabel(warning!, warning: true),
                    ],
                  ),
                ),
                Positioned.fill(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(onTap: onTap),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
