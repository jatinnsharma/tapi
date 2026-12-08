import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/passport_palette.dart';
import '../domain/passport_stamp.dart';
import 'stamp_cluster.dart';
import 'stamp_view.dart';

/// Logical size of the story card: 9:16, rendered at 3× = 1080 × 1920.
const storyCardSize = Size(360, 640);
const storyPixelRatio = 3.0;

/// Shares one passport page as an Instagram / WhatsApp story image.
class PassportStoryScreen extends StatefulWidget {
  const PassportStoryScreen({super.key, required this.stamp});

  final PassportStamp stamp;

  @override
  State<PassportStoryScreen> createState() => _PassportStoryScreenState();
}

class _PassportStoryScreenState extends State<PassportStoryScreen> {
  final _boundaryKey = GlobalKey();
  bool _sharing = false;

  Future<void> _share() async {
    setState(() => _sharing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final boundary =
          _boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: storyPixelRatio);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw StateError('Could not render the image.');

      final dir = await getTemporaryDirectory();
      final name = 'passport-story-${widget.stamp.city.id}.png';
      final file = File(p.join(dir.path, name));
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: 'My ${widget.stamp.city.name} passport page · Tabi',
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
    return Scaffold(
      appBar: AppBar(title: const Text('Share page')),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 96),
        child: Center(
          child: FittedBox(
            child: RepaintBoundary(
              key: _boundaryKey,
              child: PassportStoryCard(stamp: widget.stamp),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _sharing ? null : _share,
        backgroundColor: AppTheme.forest,
        foregroundColor: PassportPalette.paper,
        icon: _sharing
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: PassportPalette.paper,
                ),
              )
            : const Icon(Icons.ios_share),
        label: const Text('Share to story'),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }
}

/// A 9:16 passport page: green cover, the paper page with the city's stamp
/// and spots, its visa and dates, event stamps, and the Tabi mark.
class PassportStoryCard extends StatelessWidget {
  const PassportStoryCard({super.key, required this.stamp});

  final PassportStamp stamp;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    TextStyle? gold(TextStyle? style, double spacing) => style?.copyWith(
      color: PassportPalette.gold,
      fontWeight: FontWeight.w800,
      letterSpacing: spacing,
    );
    final progress = stamp.spotProgressLabel;
    final details = [
      stamp.visaType.label,
      ?progress,
      'since ${DateFormat('d MMM yyyy').format(stamp.earnedAt)}',
    ].join(' · ');

    return SizedBox.fromSize(
      size: storyCardSize,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [PassportPalette.cover, PassportPalette.coverDeep],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 36, 20, 28),
          child: Column(
            children: [
              Text('TABI EXPLORER PASSPORT', style: gold(text.labelLarge, 3)),
              const SizedBox(height: 18),
              // The page takes whatever the words below leave, so the card
              // never overflows.
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: PassportPalette.paper,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: PassportPalette.gold, width: 2),
                  ),
                  child: Column(
                    children: [
                      Text(
                        stamp.city.state.toUpperCase(),
                        style: text.labelSmall?.copyWith(
                          color: AppTheme.inkMuted,
                          letterSpacing: 1.4,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Expanded(child: StampCluster(stamp: stamp)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                stamp.city.name,
                textAlign: TextAlign.center,
                style: text.headlineMedium?.copyWith(
                  color: PassportPalette.paper,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                details,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: PassportPalette.paper.withValues(alpha: 0.85),
                ),
              ),
              if (stamp.eventStamps.isNotEmpty) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final event in stamp.eventStamps.take(2))
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: PassportPalette.paper,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: EventSealView(stamp: event, size: 70),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Text('explored with Tabi', style: gold(text.titleSmall, 1.5)),
            ],
          ),
        ),
      ),
    );
  }
}
