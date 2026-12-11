import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/passport_palette.dart';
import '../../../core/theme/passport_paper.dart';
import '../../auth/application/display_name_provider.dart';
import '../application/passport_service.dart';
import '../data/passport_local_store.dart';
import '../domain/passport_event.dart';
import '../domain/passport_region.dart';
import '../domain/passport_stamp.dart';
import '../domain/stamp_events.dart';
import 'check_in_screen.dart';
import 'stamp_cluster.dart';
import 'spot_question_sheet.dart';
import 'stamp_moment.dart';
import 'story_share_screen.dart';
import 'stamp_view.dart';

/// `/passport-stamps`: the passport book. A leather cover with gold foil,
/// the holder's page, observations, then one visa page per city: its stamp
/// in the middle and its spots' seals around it. Pages are security paper
/// and turn like paper. With no stamps yet the book still opens, on an
/// empty visa page.
class PassportBookScreen extends ConsumerWidget {
  const PassportBookScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stampsAsync = ref.watch(passportStampsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Passport'),
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code_scanner_rounded),
            tooltip: 'Check in at a spot',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const CheckInScreen()),
            ),
          ),
        ],
      ),
      body: NewStampsWatcher(
        child: stampsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => ListView(
            padding: AppSpacing.page,
            children: const [
              EmptyStateCard(
                icon: Icons.error_outline,
                title: 'Could not open your passport',
                message: 'Please try again in a moment.',
              ),
            ],
          ),
          data: (stamps) => PassportBook(stamps: stamps),
        ),
      ),
    );
  }
}

/// The book itself: the user's own, or a friend's ([own] false, with
/// [holderName]). A friend's book has no passport number and no sharing.
class PassportBook extends ConsumerStatefulWidget {
  const PassportBook({
    super.key,
    required this.stamps,
    this.holderName,
    this.own = true,
  });

  final List<PassportStamp> stamps;
  final String? holderName;
  final bool own;

  @override
  ConsumerState<PassportBook> createState() => _PassportBookState();
}

class _PassportBookState extends ConsumerState<PassportBook> {
  final _controller = PageController();
  var _page = 0;

  /// Cover, holder's page and observations come before the visa pages.
  static const _frontPages = 3;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _turnTo(int page) => _controller.animateToPage(
    page,
    duration: const Duration(milliseconds: 650),
    curve: Curves.easeInOutCubic,
  );

  void _openStamp(PassportStamp stamp) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _StampDetailScreen(stamp, own: widget.own),
    ),
  );

  void _sharePage(PassportStamp stamp) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => PassportStoryScreen(stamp: stamp)),
  );

  String get _pageLabel => switch (_page) {
    0 => 'Cover',
    1 => 'Holder',
    2 => 'Observations',
    _ when widget.stamps.isEmpty => 'Visas',
    _ => 'Page ${_page - _frontPages + 1} of ${widget.stamps.length}',
  };

  @override
  Widget build(BuildContext context) {
    final stamps = widget.stamps;
    final text = Theme.of(context).textTheme;
    final muted = AppColors.of(context).textSecondary;
    // Perforated through every page, like a real passport's number.
    final number = widget.own
        ? ref.watch(passportIdentityProvider).value?.number
        : null;

    final int pageCount = _frontPages + math.max(stamps.length, 1);
    Widget pageAt(int index) => switch (index) {
      0 => _CoverPage(onOpen: () => _turnTo(1)),
      1 => _HolderPage(
        stamps: stamps,
        holderName: widget.holderName,
        own: widget.own,
      ),
      2 => _ObservationsPage(stamps: stamps, number: number),
      _ when stamps.isEmpty => _EmptyVisaPage(
        page: index,
        number: number,
        own: widget.own,
      ),
      _ => _CityPage(
        stamp: stamps[index - _frontPages],
        page: index,
        number: number,
        onOpen: () => _openStamp(stamps[index - _frontPages]),
        onShare: widget.own
            ? () => _sharePage(stamps[index - _frontPages])
            : null,
      ),
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  stamps.isEmpty
                      ? 'No stamps yet'
                      : '${stamps.length} '
                            '${stamps.length == 1 ? 'city' : 'cities'} stamped',
                  style: text.titleSmall?.copyWith(
                    color: muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(_pageLabel, style: text.labelLarge?.copyWith(color: muted)),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 22, 22),
            // The PageView takes the swipes and shows the open page; while
            // a page turns, the layer on top draws it (pages turn right to
            // left, like a book: the page lifts at its free edge and folds
            // over the spine, showing the next one underneath).
            child: Stack(
              children: [
                PageView.builder(
                  controller: _controller,
                  itemCount: pageCount,
                  onPageChanged: (page) {
                    HapticFeedback.selectionClick();
                    setState(() => _page = page);
                  },
                  itemBuilder: (context, index) => _OpenPage(
                    controller: _controller,
                    index: index,
                    child: pageAt(index),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: _TurningPages(
                      controller: _controller,
                      count: pageCount,
                      pageAt: pageAt,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The page in the PageView: shown while it lies open, hidden while it
/// turns (then [_TurningPages] draws it).
class _OpenPage extends StatelessWidget {
  const _OpenPage({
    required this.controller,
    required this.index,
    required this.child,
  });

  final PageController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        final page = _pagePosition(controller) ?? index.toDouble();
        final open = (page - index).abs() < 0.001;
        return open ? child! : const SizedBox.expand();
      },
    );
  }
}

/// Where the book is: 1.4 means page 1 is 40% turned. Null before layout.
double? _pagePosition(PageController controller) {
  if (!controller.hasClients || !controller.position.haveDimensions) {
    return null;
  }
  return controller.page;
}

/// A page turning right to left: it stays on the spine (left edge), lifts
/// at its free right edge and folds over until it's edge-on, darkening as
/// it bends away from the light. The next page lies flat underneath, in
/// its shadow until the turning page is out of the way. Turning back runs
/// the same in reverse.
class _TurningPages extends StatelessWidget {
  const _TurningPages({
    required this.controller,
    required this.count,
    required this.pageAt,
  });

  final PageController controller;
  final int count;
  final Widget Function(int index) pageAt;

  @override
  Widget build(BuildContext context) {
    final shadow = Theme.of(context).colorScheme.shadow;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final page = _pagePosition(controller);
        if (page == null) return const SizedBox.shrink();
        final turning = page.floor().clamp(0, count - 1);
        final f = (page - turning).clamp(0.0, 1.0);
        if (f < 0.001 || f > 0.999) return const SizedBox.shrink();
        return Stack(
          fit: StackFit.expand,
          children: [
            if (turning + 1 < count)
              Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(child: pageAt(turning + 1)),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: shadow.withValues(alpha: 0.3 * (1 - f)),
                      borderRadius: passportPageRadius,
                    ),
                  ),
                ],
              ),
            Transform(
              alignment: Alignment.centerLeft,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(f * math.pi / 2),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(child: pageAt(turning)),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: passportPageRadius,
                      gradient: LinearGradient(
                        colors: [
                          shadow.withValues(alpha: 0.04 * f),
                          shadow.withValues(alpha: 0.4 * f),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A passport page: security paper ([PassportPaperPainter]) with the
/// passport [number] perforated down its free edge, and the edges of the
/// pages under it showing at the side. [laminated] adds the holographic
/// film of the holder's page.
class _Paper extends StatelessWidget {
  const _Paper({
    required this.child,
    this.seed = 0,
    this.number,
    this.rosette = true,
    this.laminated = false,
  });

  final Widget child;
  final int seed;
  final String? number;
  final bool rosette;
  final bool laminated;

  @override
  Widget build(BuildContext context) {
    final shadow = Theme.of(context).colorScheme.shadow;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: passportPageRadius,
        boxShadow: [
          BoxShadow(
            color: shadow.withValues(alpha: 0.18),
            blurRadius: 16,
            offset: const Offset(4, 8),
          ),
          // The edges of the pages underneath.
          const BoxShadow(
            color: PassportPalette.paperShade,
            offset: Offset(6, 4),
          ),
          const BoxShadow(
            color: PassportPalette.paperEdge,
            offset: Offset(4, 3),
          ),
          const BoxShadow(
            color: PassportPalette.paperShade,
            offset: Offset(2, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: passportPageRadius,
        child: CustomPaint(
          isComplex: true,
          painter: PassportPaperPainter(seed: seed, rosette: rosette),
          foregroundPainter: laminated
              ? const PassportLaminatePainter()
              : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 26, 26, 24),
                child: child,
              ),
              if (number case final number?)
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 6,
                  child: Center(
                    child: RotatedBox(
                      quarterTurns: 1,
                      child: PerforatedNumber(number),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small print on the paper: field labels and section names.
TextStyle? _printLabel(TextTheme text) => text.labelSmall?.copyWith(
  color: PassportPalette.printInk,
  letterSpacing: 0.8,
  fontWeight: FontWeight.w600,
);

/// A heading printed on the paper, in Hindi over English.
class _PrintedHeading extends StatelessWidget {
  const _PrintedHeading({required this.hindi, required this.english});

  final String hindi;
  final String english;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          hindi,
          style: text.labelMedium?.copyWith(
            color: PassportPalette.printInk,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          english,
          textAlign: TextAlign.center,
          style: text.titleSmall?.copyWith(
            color: PassportPalette.printInk,
            fontWeight: FontWeight.w800,
            letterSpacing: 4,
          ),
        ),
      ],
    );
  }
}

/// Pebbled leather, gold foil and a blind-debossed border. The foil
/// catches the light: a sweep across it as the cover appears, then it
/// follows the phone's tilt.
class _CoverPage extends StatefulWidget {
  const _CoverPage({required this.onOpen});

  final VoidCallback onOpen;

  @override
  State<_CoverPage> createState() => _CoverPageState();
}

class _CoverPageState extends State<_CoverPage>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  StreamSubscription<AccelerometerEvent>? _tiltSub;
  var _tilt = 0.5;
  var _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.of(context).disableAnimations) {
      _sweep.value = 1;
      return;
    }
    _sweep.forward();
    if (Platform.isAndroid || Platform.isIOS) {
      _tiltSub =
          accelerometerEventStream(
            samplingPeriod: SensorInterval.uiInterval,
          ).listen(
            (event) {
              // Tipping the phone left or right moves the light across.
              final target = (0.5 - event.x / 14).clamp(0.0, 1.0);
              final next = _tilt + (target - _tilt) * 0.2;
              if ((next - _tilt).abs() > 0.004) {
                setState(() => _tilt = next);
              }
            },
            onError: (Object _) {},
            cancelOnError: true,
          );
    }
  }

  @override
  void dispose() {
    _tiltSub?.cancel();
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final shadow = Theme.of(context).colorScheme.shadow;
    TextStyle? foil(TextStyle? style, double spacing) => style?.copyWith(
      color: PassportPalette.gold,
      fontWeight: FontWeight.w800,
      letterSpacing: spacing,
    );

    return GestureDetector(
      onTap: widget.onOpen,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: passportPageRadius,
          boxShadow: [
            BoxShadow(
              color: shadow.withValues(alpha: 0.3),
              blurRadius: 18,
              offset: const Offset(4, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: passportPageRadius,
          child: CustomPaint(
            isComplex: true,
            painter: const PassportCoverPainter(),
            child: SizedBox.expand(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(44, 36, 28, 28),
                child: AnimatedBuilder(
                  animation: _sweep,
                  builder: (context, _) {
                    final eased = Curves.easeInOut.transform(_sweep.value);
                    final sheen = _sweep.isCompleted
                        ? _tilt
                        : ui.lerpDouble(-0.1, _tilt, eased)!;
                    Widget gold(Widget child) =>
                        GoldFoil(sheen: sheen, child: child);
                    return Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            gold(
                              Text('भारत · INDIA', style: foil(text.labelLarge, 4)),
                            ),
                            const SizedBox(height: 28),
                            gold(
                              const CustomPaint(
                                size: Size.square(132),
                                painter: PassportEmblemPainter(),
                              ),
                            ),
                            const SizedBox(height: 28),
                            gold(
                              Text('पासपोर्ट', style: foil(text.titleLarge, 2)),
                            ),
                            const SizedBox(height: 2),
                            gold(
                              Text(
                                'PASSPORT',
                                style: foil(text.headlineSmall, 9),
                              ),
                            ),
                            const SizedBox(height: 14),
                            gold(
                              Text(
                                'TABI EXPLORER',
                                style: foil(text.labelLarge, 5),
                              ),
                            ),
                            const SizedBox(height: 26),
                            gold(
                              const CustomPaint(
                                size: Size(40, 26),
                                painter: EPassportChipPainter(),
                              ),
                            ),
                            const SizedBox(height: 22),
                            TextButton.icon(
                              onPressed: widget.onOpen,
                              style: TextButton.styleFrom(
                                foregroundColor: PassportPalette.goldLight,
                              ),
                              icon: const Icon(Icons.menu_book_rounded),
                              label: const Text('Open passport'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The holder's page, laminated like a real data page: photo and its
/// faded "ghost" copy, bilingual fields, a signature and the
/// machine-readable zone.
class _HolderPage extends ConsumerWidget {
  const _HolderPage({required this.stamps, this.holderName, this.own = true});

  final List<PassportStamp> stamps;
  final String? holderName;
  final bool own;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name =
        holderName ??
        (own ? ref.watch(displayNameProvider) : null) ??
        'Explorer';
    final identity = own ? ref.watch(passportIdentityProvider).value : null;
    final issued = identity == null
        ? '—'
        : DateFormat('dd MMM yyyy').format(identity.issuedOn).toUpperCase();

    return _Paper(
      seed: 1,
      number: identity?.number,
      rosette: false,
      laminated: true,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Center(
                    child: _PrintedHeading(
                      hindi: 'पासपोर्ट',
                      english: 'TABI EXPLORER PASSPORT',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(
                        child: _Field(label: 'Type', hindi: 'प्रकार', value: 'P'),
                      ),
                      const Expanded(
                        child: _Field(label: 'Code', hindi: 'कोड', value: 'TBI'),
                      ),
                      Expanded(
                        flex: 2,
                        child: _Field(
                          label: 'Passport no.',
                          hindi: 'पासपोर्ट सं.',
                          value: identity?.number ?? '—',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Portrait(initial: name, width: 92),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Field(
                              label: 'Name',
                              hindi: 'नाम',
                              value: name.toUpperCase(),
                            ),
                            const _Field(
                              label: 'Nationality',
                              hindi: 'राष्ट्रीयता',
                              value: 'EXPLORER',
                            ),
                            _Field(
                              label: 'Date of issue',
                              hindi: 'जारी करने की तिथि',
                              value: issued,
                            ),
                            const _Field(
                              label: 'Place of issue',
                              hindi: 'जारी करने का स्थान',
                              value: 'TABI · INDIA',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: _Signature(name: name)),
                      const SizedBox(width: 12),
                      // The ghost image: a small faded copy of the photo.
                      Opacity(
                        opacity: 0.3,
                        child: _Portrait(initial: name, width: 40),
                      ),
                    ],
                  ),
                  const Spacer(),
                  const SizedBox(height: 14),
                  _MachineZone(name: name, number: identity?.number),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A printed field: "नाम / NAME" over the typed value.
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.hindi, required this.value});

  final String label;
  final String hindi;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '$hindi / ${label.toUpperCase()}',
              style: _printLabel(text),
            ),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.titleSmall?.copyWith(
              color: AppTheme.ink,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// The holder's photo: their initial on the pale photo background in a
/// thin frame, 3 : 4 like a passport photo.
class _Portrait extends StatelessWidget {
  const _Portrait({required this.initial, required this.width});

  final String initial;
  final double width;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final trimmed = initial.trim();
    final letter = trimmed.isEmpty ? '?' : trimmed.substring(0, 1).toUpperCase();
    return Container(
      width: width,
      height: width * 4 / 3,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [PassportPalette.paperLight, PassportPalette.photo],
        ),
        border: Border.all(color: PassportPalette.paperShade),
      ),
      child: ExcludeSemantics(
        child: Text(
          letter,
          style: (width > 60 ? text.displaySmall : text.titleLarge)?.copyWith(
            color: AppTheme.forest,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// The holder's signature, in a slanted hand over a printed line.
class _Signature extends StatelessWidget {
  const _Signature({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text.titleLarge?.copyWith(
            color: PassportPalette.inkIndigo,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w400,
          ),
        ),
        Container(
          height: 0.8,
          color: PassportPalette.printInk.withValues(alpha: 0.5),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            "धारक के हस्ताक्षर / HOLDER'S SIGNATURE",
            style: _printLabel(text),
          ),
        ),
      ],
    );
  }
}

/// "Observations", the page a real passport keeps for notes. Tabi's keeps
/// the totals, milestone badges and regions.
class _ObservationsPage extends ConsumerWidget {
  const _ObservationsPage({required this.stamps, this.number});

  final List<PassportStamp> stamps;
  final String? number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final spots = stamps.fold<int>(0, (n, s) => n + s.spotStamps.length);
    final explorers = stamps.where((s) => s.isExplorer).length;
    final next = nextMilestone(stamps.length);
    final cities = ref.watch(passportCitiesProvider).value;
    final label = _printLabel(text);

    return _Paper(
      seed: 2,
      number: number,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Center(
              child: _PrintedHeading(hindi: 'टिप्पणियाँ', english: 'OBSERVATIONS'),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                _Total(value: stamps.length, label: 'Cities'),
                _Total(value: spots, label: 'Spots'),
                _Total(value: explorers, label: 'Explorer visas'),
              ],
            ),
            const _Rule(),
            Text('MILESTONES', style: label),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final milestone in passportMilestones)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: _MilestoneBadge(
                      places: milestone,
                      reached: stamps.length >= milestone,
                    ),
                  ),
              ],
            ),
            if (next != null) ...[
              const SizedBox(height: 8),
              Text(
                '${next - stamps.length} more '
                '${next - stamps.length == 1 ? 'city' : 'cities'} to the '
                '$next-place badge',
                style: text.bodySmall?.copyWith(color: AppTheme.inkMuted),
              ),
            ],
            if (cities != null && cities.isNotEmpty) ...[
              const _Rule(),
              Text(
                'REGIONS · ${passportCountry.toUpperCase()} '
                '${stamps.length} / ${cities.length} CITIES',
                style: label,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final region in regionProgress(stamps, cities).take(8))
                    _RegionChip(region: region),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A thin printed rule between sections.
class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Container(
        height: 0.8,
        color: PassportPalette.printInk.withValues(alpha: 0.25),
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            '$value',
            style: text.headlineSmall?.copyWith(
              color: AppTheme.ink,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: text.labelSmall?.copyWith(color: AppTheme.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _MilestoneBadge extends StatelessWidget {
  const _MilestoneBadge({required this.places, required this.reached});

  final int places;
  final bool reached;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = reached ? PassportPalette.gold : PassportPalette.paperEdge;
    return Semantics(
      label: reached
          ? '$places-place badge earned'
          : '$places-place badge not earned yet',
      child: Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: reached ? PassportPalette.gold.withValues(alpha: 0.15) : null,
          border: Border.all(color: color, width: 2),
        ),
        child: Text(
          '$places',
          style: text.titleMedium?.copyWith(
            color: reached ? PassportPalette.inkMaroon : AppTheme.inkMuted,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

/// A state on the holder page: "Rajasthan 2 / 7", gold with a tick once
/// every city in it is stamped (the region badge).
class _RegionChip extends StatelessWidget {
  const _RegionChip({required this.region});

  final RegionProgress region;

  @override
  Widget build(BuildContext context) {
    final complete = region.complete;
    final color = complete ? PassportPalette.gold : PassportPalette.paperEdge;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: complete ? PassportPalette.gold.withValues(alpha: 0.15) : null,
        border: Border.all(color: color, width: complete ? 2 : 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (complete) ...[
            const Icon(
              Icons.verified_rounded,
              size: 16,
              color: PassportPalette.inkMaroon,
            ),
            const SizedBox(width: 4),
          ],
          Text(
            '${region.state} · ${region.label}',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: complete ? PassportPalette.inkMaroon : AppTheme.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// The two lines of `<` at the bottom of a real passport's data page.
class _MachineZone extends StatelessWidget {
  const _MachineZone({required this.name, required this.number});

  final String name;
  final String? number;

  @override
  Widget build(BuildContext context) {
    String line(String value) =>
        (value + '<' * 44).substring(0, 44).replaceAll(' ', '<');
    final holder = name.toUpperCase().replaceAll(RegExp('[^A-Z]'), '<');
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      color: AppTheme.ink,
      letterSpacing: 1.4,
    );
    return ExcludeSemantics(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        color: PassportPalette.paperLight.withValues(alpha: 0.65),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(line('P<TBI$holder<<EXPLORER'), style: style),
              Text(line('${number ?? ''}<IND<<TABI'), style: style),
            ],
          ),
        ),
      ),
    );
  }
}

/// One city's visa page: its stamp in the middle, its spots' seals around
/// it (faded outlines until visited), and how far to the Explorer visa.
class _CityPage extends StatelessWidget {
  const _CityPage({
    required this.stamp,
    required this.page,
    required this.onOpen,
    this.number,
    this.onShare,
  });

  final PassportStamp stamp;

  /// The number printed in the page's corner.
  final int page;
  final VoidCallback onOpen;
  final String? number;

  /// Shares the page as a story; null in a friend's passport.
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final progress = stamp.spotProgressLabel;
    final missing = stamp.spotsNeededForExplorer - stamp.spotStamps.length;

    return _Paper(
      seed: page,
      number: number,
      child: Column(
        children: [
          _VisaHeader(page: page, onShare: onShare),
          if (onShare != null && stamp.spotQuestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SpotQuestionBanner(stamp: stamp),
            ),
          Expanded(child: StampCluster(stamp: stamp, onOpen: onOpen)),
          if (stamp.eventStamps.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final event in stamp.eventStamps.take(3))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: EventSealView(stamp: event, size: 84),
                    ),
                ],
              ),
            ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              _PagePill(label: stamp.visaType.label, gold: stamp.isExplorer),
              if (progress != null) _PagePill(label: progress),
            ],
          ),
          if (!stamp.isExplorer && stamp.spots.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '$missing more ${missing == 1 ? 'spot' : 'spots'} for the '
              'Explorer visa',
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: AppTheme.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// "वीज़ा / VISAS" across the top of a visa page, the page number in its
/// outer corner, and the share button.
class _VisaHeader extends StatelessWidget {
  const _VisaHeader({required this.page, this.onShare});

  final int page;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 40,
          child: onShare == null
              ? null
              : IconButton(
                  onPressed: onShare,
                  tooltip: 'Share page as a story',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.ios_share,
                    color: PassportPalette.printInk,
                  ),
                ),
        ),
        const Expanded(
          child: _PrintedHeading(hindi: 'वीज़ा', english: 'VISAS'),
        ),
        SizedBox(
          width: 40,
          child: Text(
            '$page',
            textAlign: TextAlign.right,
            style: text.titleSmall?.copyWith(
              color: PassportPalette.printInk,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// The first visa page while the passport has no stamps: a dotted ring
/// where the first one will land.
class _EmptyVisaPage extends StatelessWidget {
  const _EmptyVisaPage({required this.page, required this.own, this.number});

  final int page;
  final bool own;
  final String? number;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final faint = PassportPalette.printInk.withValues(alpha: 0.6);
    return _Paper(
      seed: page,
      number: number,
      child: Column(
        children: [
          _VisaHeader(page: page),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: 150,
                      child: CustomPaint(
                        painter: const _DashedRingPainter(),
                        child: Center(
                          child: Icon(
                            Icons.approval_outlined,
                            size: 44,
                            color: faint,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      own
                          ? 'Your first stamp lands here'
                          : 'No cities stamped yet',
                      textAlign: TextAlign.center,
                      style: text.titleMedium?.copyWith(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (own) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Reach a place on a trip (with the live photo) and '
                        'that city stamps this page.',
                        textAlign: TextAlign.center,
                        style: text.bodySmall?.copyWith(
                          color: AppTheme.inkMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedRingPainter extends CustomPainter {
  const _DashedRingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = PassportPalette.printInk.withValues(alpha: 0.4);
    final ring = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.shortestSide / 2 - 1,
    );
    const dashes = 36;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(
        ring,
        i * 2 * math.pi / dashes,
        math.pi / dashes,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashedRingPainter old) => false;
}

class _PagePill extends StatelessWidget {
  const _PagePill({required this.label, this.gold = false});

  final String label;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final color = gold ? PassportPalette.gold : PassportPalette.printInk;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color, width: gold ? 2 : 1),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: gold ? PassportPalette.inkMaroon : AppTheme.inkMuted,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _StampDetailScreen extends StatefulWidget {
  const _StampDetailScreen(this.stamp, {this.own = true});

  final PassportStamp stamp;

  /// False for a friend's stamp: no sharing.
  final bool own;

  @override
  State<_StampDetailScreen> createState() => _StampDetailScreenState();
}

class _StampDetailScreenState extends State<_StampDetailScreen> {
  final _boundaryKey = GlobalKey();
  bool _sharing = false;

  Future<void> _share() async {
    setState(() => _sharing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final boundary =
          _boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw StateError('Could not render the image.');

      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'stamp-${widget.stamp.city.id}.png'));
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: 'My ${widget.stamp.city.name} stamp · explored with Tabi',
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not create the image. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stamp = widget.stamp;
    final text = Theme.of(context).textTheme;
    final muted = text.bodyMedium?.copyWith(color: AppTheme.inkMuted);
    final rarity = rarityMark(stamp.rarity);

    return Scaffold(
      appBar: AppBar(
        title: Text(stamp.city.name),
        actions: [
          if (widget.own)
            IconButton(
              icon: const Icon(Icons.auto_awesome_mosaic_outlined),
              tooltip: 'Share page as a story',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PassportStoryScreen(stamp: stamp),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          RepaintBoundary(
            key: _boundaryKey,
            child: ClipRRect(
              borderRadius: passportPageRadius,
              child: CustomPaint(
                painter: PassportPaperPainter(seed: stamp.serial),
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                children: [
                  StampView(stamp: stamp, size: 220),
                  const SizedBox(height: 16),
                  Text(
                    '${stamp.city.name}, ${stamp.city.state}',
                    textAlign: TextAlign.center,
                    style: text.titleLarge?.copyWith(
                      color: AppTheme.ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${stamp.visaType.label} · '
                    '${DateFormat.yMMMMd().format(stamp.earnedAt)} · '
                    '${stamp.serialLabel}',
                    textAlign: TextAlign.center,
                    style: muted,
                  ),
                  if (rarity != null) Text(rarity, style: muted),
                  const SizedBox(height: 4),
                  Text(
                    'Tabi Explorer Passport',
                    style: text.labelSmall?.copyWith(
                      color: AppTheme.inkMuted,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
                ),
              ),
            ),
          ),
          if (stamp.spots.isNotEmpty) ...[
            const SizedBox(height: 20),
            SectionHeader(title: 'Spots · ${stamp.spotProgressLabel}'),
            for (final spot in stamp.spots)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: SpotSealView(
                      spot: spot,
                      stamp: stamp.stampFor(spot.id),
                      size: 46,
                    ),
                  ),
                ),
                title: Text(spot.name),
                subtitle: Text(switch (stamp.stampFor(spot.id)) {
                  final earned? =>
                    'Stamped ${DateFormat.yMMMEd().format(earned.earnedAt)}',
                  null => 'Not visited yet',
                }),
                trailing: switch (rarityMark(spot.rarity)) {
                  final mark? => Text(mark, style: muted),
                  null => null,
                },
              ),
          ],
          if (stamp.events.isNotEmpty) ...[
            const SizedBox(height: 20),
            const SectionHeader(title: 'Seasonal & festival stamps'),
            for (final event in stamp.events)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  eventSealStyle(event.kind).icon,
                  color: eventSealStyle(event.kind).ink,
                ),
                title: Text(event.name),
                subtitle: Text(_eventStatus(stamp, event)),
                trailing: switch (rarityMark(event.rarity)) {
                  final mark? => Text(mark, style: muted),
                  null => null,
                },
              ),
          ],
          if (stamp.placeNames.isNotEmpty) ...[
            const SizedBox(height: 20),
            SectionHeader(
              title:
                  '${stamp.placeNames.length} '
                  '${stamp.placeNames.length == 1 ? 'place' : 'places'} '
                  'reached',
            ),
            for (final name in stamp.placeNames)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.place_outlined),
                title: Text(name),
              ),
          ],
        ],
      ),
      floatingActionButton: !widget.own
          ? null
          : FloatingActionButton.extended(
              onPressed: _sharing ? null : _share,
              backgroundColor: AppTheme.forest,
              foregroundColor: AppColors.of(context).surface,
              icon: _sharing
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.of(context).surface,
                      ),
                    )
                  : const Icon(Icons.ios_share),
              label: const Text('Share stamp'),
            ),
    );
  }
}

/// "Stamped 24 Nov 2026", "Next: 18–27 Feb every year" or "Over".
String _eventStatus(PassportStamp stamp, PassportEvent event) {
  final earned = stamp.eventStampFor(event.id);
  if (earned != null) {
    return 'Stamped ${DateFormat.yMMMEd().format(earned.earnedAt)}';
  }
  final next = event.nextWindow(DateTime.now());
  return next == null ? 'Over for now' : 'Next: ${next.label}';
}
