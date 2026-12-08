import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/passport_palette.dart';
import '../../auth/application/display_name_provider.dart';
import '../application/passport_service.dart';
import '../data/passport_local_store.dart';
import '../domain/passport_stamp.dart';
import '../domain/stamp_events.dart';
import 'stamp_moment.dart';
import 'stamp_view.dart';

/// `/passport-stamps`: the passport book. A cover, the holder's page, then
/// one page per city: its visa stamp in the middle and its spots' seals
/// around it. Pages turn like paper.
class PassportBookScreen extends ConsumerWidget {
  const PassportBookScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stampsAsync = ref.watch(passportStampsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Passport')),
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
          data: (stamps) => stamps.isEmpty
              ? ListView(
                  padding: AppSpacing.page,
                  children: const [
                    EmptyStateCard(
                      icon: Icons.approval_outlined,
                      title: 'No stamps yet',
                      message:
                          'Reach a place on a trip (with the live photo) and '
                          'that city stamps your passport.',
                    ),
                  ],
                )
              : _PassportBook(stamps: stamps),
        ),
      ),
    );
  }
}

class _PassportBook extends StatefulWidget {
  const _PassportBook({required this.stamps});

  final List<PassportStamp> stamps;

  @override
  State<_PassportBook> createState() => _PassportBookState();
}

class _PassportBookState extends State<_PassportBook> {
  final _controller = PageController();
  var _page = 0;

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
    MaterialPageRoute<void>(builder: (_) => _StampDetailScreen(stamp)),
  );

  String get _pageLabel => switch (_page) {
    0 => 'Cover',
    1 => 'Holder',
    _ => 'Page ${_page - 1} of ${widget.stamps.length}',
  };

  @override
  Widget build(BuildContext context) {
    final stamps = widget.stamps;
    final text = Theme.of(context).textTheme;
    final muted = AppColors.of(context).textSecondary;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${stamps.length} '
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: PageView.builder(
              controller: _controller,
              itemCount: stamps.length + 2,
              onPageChanged: (page) => setState(() => _page = page),
              itemBuilder: (context, index) => _FlipPage(
                controller: _controller,
                index: index,
                child: switch (index) {
                  0 => _CoverPage(onOpen: () => _turnTo(1)),
                  1 => _HolderPage(stamps: stamps),
                  _ => _CityPage(
                    stamp: stamps[index - 2],
                    page: index - 1,
                    onOpen: () => _openStamp(stamps[index - 2]),
                  ),
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Turns pages like paper: the next page swings down from the spine onto
/// the one under it, which stays put and falls into shadow. Turning back
/// lifts it off again.
class _FlipPage extends StatelessWidget {
  const _FlipPage({
    required this.controller,
    required this.index,
    required this.child,
  });

  final PageController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shadow = Theme.of(context).colorScheme.shadow;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return AnimatedBuilder(
          animation: controller,
          child: child,
          builder: (context, child) {
            var page = index.toDouble();
            if (controller.hasClients && controller.position.haveDimensions) {
              page = controller.page ?? page;
            }
            // 1: the next page, edge-on; 0: open flat; -1: covered.
            final t = (index - page).clamp(-1.0, 1.0);
            if (t == 0) return child!;
            if (t > 0) {
              return Transform.translate(
                offset: Offset(-t * width, 0),
                child: Transform(
                  alignment: Alignment.centerLeft,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0012)
                    ..rotateY(-t * math.pi / 2),
                  child: child,
                ),
              );
            }
            return Transform.translate(
              offset: Offset(-t * width, 0),
              child: Stack(
                children: [
                  child!,
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: shadow.withValues(alpha: 0.3 * -t),
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// A passport page: paper, a faint edge and a soft shadow.
class _Paper extends StatelessWidget {
  const _Paper({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: PassportPalette.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PassportPalette.paperEdge, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _CoverPage extends StatelessWidget {
  const _CoverPage({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    TextStyle? gold(TextStyle? style, double spacing) => style?.copyWith(
      color: PassportPalette.gold,
      fontWeight: FontWeight.w800,
      letterSpacing: spacing,
    );

    return GestureDetector(
      onTap: onOpen,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [PassportPalette.cover, PassportPalette.coverDeep],
          ),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('भारत · INDIA', style: gold(text.labelLarge, 3)),
                const SizedBox(height: 28),
                Container(
                  width: 124,
                  height: 124,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: PassportPalette.gold, width: 2),
                  ),
                  child: const Icon(
                    Icons.travel_explore,
                    color: PassportPalette.gold,
                    size: 64,
                  ),
                ),
                const SizedBox(height: 28),
                Text('TABI', style: gold(text.displaySmall, 10)),
                const SizedBox(height: 4),
                Text('EXPLORER PASSPORT', style: gold(text.titleMedium, 4)),
                const SizedBox(height: 36),
                OutlinedButton.icon(
                  onPressed: onOpen,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: PassportPalette.gold,
                    side: const BorderSide(color: PassportPalette.gold),
                  ),
                  icon: const Icon(Icons.menu_book_rounded),
                  label: const Text('Open passport'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The holder's page: name, photo, passport number, issue date, totals,
/// milestone badges and a machine-readable zone.
class _HolderPage extends ConsumerWidget {
  const _HolderPage({required this.stamps});

  final List<PassportStamp> stamps;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final name = ref.watch(displayNameProvider) ?? 'Explorer';
    final identity = ref.watch(passportIdentityProvider).value;
    final spots = stamps.fold<int>(0, (n, s) => n + s.spotStamps.length);
    final explorers = stamps.where((s) => s.isExplorer).length;
    final next = nextMilestone(stamps.length);
    final issued = identity == null
        ? '—'
        : DateFormat('d MMM yyyy').format(identity.issuedOn);
    final label = text.labelSmall?.copyWith(
      color: AppTheme.inkMuted,
      letterSpacing: 1.2,
      fontWeight: FontWeight.w700,
    );

    return _Paper(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('PASSPORT · पासपोर्ट', style: label)),
                Text('TYPE P', style: label),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    border: Border.all(color: PassportPalette.paperEdge),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: AppAvatar(initial: name, size: 88),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Field(label: 'Name', value: name),
                      _Field(
                        label: 'Passport no.',
                        value: identity?.number ?? '—',
                      ),
                      _Field(label: 'Date of issue', value: issued),
                      const _Field(label: 'Issued by', value: 'Tabi · India'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _Total(value: stamps.length, label: 'Cities'),
                _Total(value: spots, label: 'Spots'),
                _Total(value: explorers, label: 'Explorer visas'),
              ],
            ),
            const SizedBox(height: 16),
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
            const SizedBox(height: 18),
            _MachineZone(name: name, number: identity?.number),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: text.labelSmall?.copyWith(
              color: AppTheme.inkMuted,
              letterSpacing: 1,
            ),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.titleSmall?.copyWith(
              color: AppTheme.ink,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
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

/// The two lines of `<` at the bottom of a real passport.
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
    );
  }
}

/// One city's page: its visa stamp in the middle, its spots' seals around
/// it (faded outlines until visited), and how far to the Explorer visa.
class _CityPage extends StatelessWidget {
  const _CityPage({
    required this.stamp,
    required this.page,
    required this.onOpen,
  });

  final PassportStamp stamp;
  final int page;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final label = text.labelSmall?.copyWith(
      color: AppTheme.inkMuted,
      letterSpacing: 1.2,
      fontWeight: FontWeight.w700,
    );
    final progress = stamp.spotProgressLabel;
    final missing = stamp.spotsNeededForExplorer - stamp.spotStamps.length;

    return _Paper(
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text('VISAS · ENTRIES', style: label)),
              Text('PAGE $page', style: label),
            ],
          ),
          Expanded(child: _StampCluster(stamp: stamp, onOpen: onOpen)),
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

/// The main stamp in the centre with the spot seals in a ring around it.
class _StampCluster extends StatelessWidget {
  const _StampCluster({required this.stamp, required this.onOpen});

  final PassportStamp stamp;
  final VoidCallback onOpen;

  static const _seal = 74.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final side = math.min(width, height);
        final spots = stamp.spots;

        if (spots.isEmpty) {
          return Center(
            child: GestureDetector(
              onTap: onOpen,
              child: StampView(stamp: stamp, size: math.min(220.0, side * 0.8)),
            ),
          );
        }

        final ring = math.max(_seal, side / 2 - _seal / 2 - 4);
        final main = (2 * (ring - _seal / 2 - 6)).clamp(80.0, 200.0);
        final centre = Offset(width / 2, height / 2);
        return Stack(
          children: [
            for (var i = 0; i < spots.length; i++)
              Positioned(
                left:
                    centre.dx +
                    math.cos(-math.pi / 2 + 2 * math.pi * i / spots.length) *
                        ring -
                    _seal / 2,
                top:
                    centre.dy +
                    math.sin(-math.pi / 2 + 2 * math.pi * i / spots.length) *
                        ring -
                    _seal / 2,
                width: _seal,
                height: _seal,
                child: Center(
                  child: SpotSealView(
                    spot: spots[i],
                    stamp: stamp.stampFor(spots[i].id),
                    size: _seal,
                  ),
                ),
              ),
            Positioned.fill(
              child: Center(
                child: GestureDetector(
                  onTap: onOpen,
                  child: StampView(stamp: stamp, size: main),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PagePill extends StatelessWidget {
  const _PagePill({required this.label, this.gold = false});

  final String label;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    final color = gold ? PassportPalette.gold : AppTheme.inkMuted;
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
  const _StampDetailScreen(this.stamp);

  final PassportStamp stamp;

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
      appBar: AppBar(title: Text(stamp.city.name)),
      body: ListView(
        padding: AppSpacing.page,
        children: [
          RepaintBoundary(
            key: _boundaryKey,
            child: Container(
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: PassportPalette.paper,
                borderRadius: BorderRadius.circular(24),
              ),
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
                    'Stamped ${DateFormat.yMMMd().format(earned.earnedAt)}',
                  null => 'Not visited yet',
                }),
                trailing: switch (rarityMark(spot.rarity)) {
                  final mark? => Text(mark, style: muted),
                  null => null,
                },
              ),
          ],
          const SizedBox(height: 20),
          SectionHeader(
            title:
                '${stamp.placeNames.length} '
                '${stamp.placeNames.length == 1 ? 'place' : 'places'} reached',
          ),
          for (final name in stamp.placeNames)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.place_outlined),
              title: Text(name),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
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
