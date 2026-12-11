import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/media_shell.dart';
import '../application/day_share_drive.dart';
import '../data/share_intents.dart';
import '../domain/calendar_month.dart';
import '../domain/day_share.dart';
import '../domain/jpeg_location.dart';

/// "Share this day": everything from a calendar day (trips, photos, videos,
/// voice notes), all picked to start with. Untick what you don't want, then
/// send it as a Google Drive link, with Quick Share, or to Telegram.
class ShareDayScreen extends ConsumerStatefulWidget {
  const ShareDayScreen({
    super.key,
    required this.day,
    required this.activity,
    this.sizeOf,
    this.tempDir,
  });

  final DateTime day;
  final DayActivity activity;

  /// For tests: a file's size (0 when it's gone).
  final int Function(String path)? sizeOf;

  /// For tests: where location-free photo copies go (the cache otherwise).
  final Future<Directory> Function()? tempDir;

  @override
  ConsumerState<ShareDayScreen> createState() => _ShareDayScreenState();
}

int _fileSize(String path) {
  try {
    final f = File(path);
    return f.existsSync() ? f.lengthSync() : 0;
  } catch (_) {
    return 0;
  }
}

enum _Way { nearby, telegram }

/// Writes [source] without its location to [target], off the UI thread.
/// False when there was nothing to remove (send the original).
Future<bool> _cleanCopy(String source, String target) =>
    Isolate.run(() => cleanCopySync(source, target));

bool cleanCopySync(String source, String target) {
  final bytes = File(source).readAsBytesSync();
  final clean = withoutLocation(bytes);
  if (clean == null || identical(clean, bytes)) return false;
  File(target).writeAsBytesSync(clean, flush: true);
  return true;
}

class _ShareDayScreenState extends ConsumerState<ShareDayScreen> {
  late final List<DayShareItem> _items = dayShareItems(
    widget.activity,
    sizeOf: widget.sizeOf ?? _fileSize,
  );

  /// Everything that's still on the phone is picked to start with.
  late final Set<String> _selected = {
    for (final i in _items)
      if (!_missing(i)) i.id,
  };
  bool _removeLocation = true;
  bool _busy = false;
  String? _message;

  /// Parts still to hand to Quick Share or Telegram.
  _Way? _sendingWay;
  List<List<DayShareItem>> _parts = const [];
  int _nextPart = 0;
  String? _telegram;

  @override
  void initState() {
    super.initState();
    unawaited(_findTelegram());
    // A Drive upload left from before (the app was closed): show it.
    unawaited(ref.read(driveDayUploaderProvider).restore());
  }

  Future<void> _findTelegram() async {
    final found = await ref.read(shareIntentsProvider).installed(
      telegramPackages,
    );
    if (mounted) setState(() => _telegram = found);
  }

  bool _missing(DayShareItem i) => i.isFile && i.bytes == 0;

  List<DayShareItem> get _chosen =>
      _items.where((i) => _selected.contains(i.id)).toList();

  void _toggle(DayShareItem i) {
    if (_missing(i)) return;
    setState(() {
      _selected.contains(i.id) ? _selected.remove(i.id) : _selected.add(i.id);
      _parts = const [];
      _sendingWay = null;
    });
  }

  // ---- Quick Share and Telegram -------------------------------------------

  Future<void> _startIntentShare(_Way way) async {
    final chosen = _chosen;
    final split = splitForSending(
      chosen,
      maxFileBytes: way == _Way.telegram ? telegramMaxFileBytes : null,
    );
    if (split.parts.isEmpty && chosen.any((i) => i.isFile)) {
      setState(
        () => _message =
            'All the chosen files are over 2 GB, too big for Telegram. Send '
            'them as a Google Drive link instead.',
      );
      return;
    }
    setState(() {
      _sendingWay = way;
      _parts = split.parts;
      _nextPart = 0;
      _message = split.tooBig.isEmpty
          ? null
          : '${split.tooBig.length} '
                '${split.tooBig.length == 1 ? 'video is' : 'videos are'} over '
                '2 GB, too big for Telegram, so '
                '${split.tooBig.length == 1 ? 'it' : 'they'} will be left out. '
                'Send ${split.tooBig.length == 1 ? 'it' : 'them'} with the '
                'Google Drive link.';
    });
    if (split.parts.isEmpty) {
      // Only trips: send the text.
      await SharePlus.instance.share(
        ShareParams(text: dayShareText(widget.day, chosen)),
      );
      return;
    }
    await _sendNextPart();
  }

  Future<void> _sendNextPart() async {
    final way = _sendingWay;
    if (way == null || _nextPart >= _parts.length) return;
    setState(() => _busy = true);
    try {
      final part = _parts[_nextPart];
      final paths = await _pathsToSend(part);
      final text = _nextPart == 0 ? dayShareText(widget.day, _chosen) : null;
      await ref
          .read(shareIntentsProvider)
          .send(
            paths: paths,
            mimeType: commonMimeType(part.map((i) => i.mimeType)),
            text: text,
            package: way == _Way.telegram ? _telegram : null,
            title: way == _Way.nearby
                ? 'Send with Quick Share or AirDrop'
                : 'Send to Telegram',
          );
      if (mounted) setState(() => _nextPart++);
    } on PlatformException catch (e) {
      if (mounted) {
        setState(
          () => _message =
              'Couldn\'t open ${way == _Way.telegram ? 'Telegram' : 'the share menu'}'
              '${e.message == null ? '' : ' (${e.message})'}.',
        );
      }
    } on FileSystemException {
      if (mounted) {
        setState(
          () => _message = 'A file is no longer on this phone. Untick it.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The files of [part] as paths, with location-free copies of JPEG photos
  /// when asked (made without re-encoding, so they're quick and full size).
  Future<List<String>> _pathsToSend(List<DayShareItem> part) async {
    if (!_removeLocation) return [for (final i in part) i.path!];
    final base = await (widget.tempDir ?? getTemporaryDirectory)();
    final dir = Directory(p.join(base.path, 'day_share'));
    if (_nextPart == 0 && dir.existsSync()) {
      await dir.delete(recursive: true);
    }
    await dir.create(recursive: true);
    final out = <String>[];
    for (final i in part) {
      if (i.mimeType != 'image/jpeg') {
        out.add(i.path!);
        continue;
      }
      final source = i.path!;
      final target = p.join(dir.path, i.sendName);
      out.add(await _cleanCopy(source, target) ? target : source);
    }
    return out;
  }

  // ---- Google Drive ---------------------------------------------------------

  Future<void> _startDrive() async {
    final uploader = ref.read(driveDayUploaderProvider);
    final saved = await uploader.store.load();
    final title = dayLabel(widget.day);
    if (saved != null && !saved.finished && saved.dayTitle != title) {
      if (!mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Another upload isn\'t finished'),
          content: Text(
            '${saved.dayTitle}: ${saved.doneFiles} of ${saved.files.length} '
            'files are on Drive. Start this day instead? What\'s already on '
            'Drive stays there.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep it'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Start this day'),
            ),
          ],
        ),
      );
      if (replace != true) return;
    }
    final job = saved != null && saved.dayTitle == title && !saved.finished
        ? null // carry on with it
        : DriveShareJob.forDay(
            widget.day,
            _chosen,
            removeLocation: _removeLocation,
          );
    setState(() => _message = null);
    unawaited(uploader.run(job: job));
  }

  Future<void> _sendLink(DriveShareJob job) async {
    await SharePlus.instance.share(
      ShareParams(text: '${job.message}\n\nPhotos and videos: ${job.link}'),
    );
  }

  // ---- UI -------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final chosen = _chosen;
    final trips = _items.where((i) => i.kind == DayShareKind.trip).toList();
    final media = _items.where((i) => i.kind != DayShareKind.trip).toList();
    final uploader = ref.watch(driveDayUploaderProvider);
    // iPhone/iPad: AirDrop and Telegram are both in the share sheet.
    final apple = switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };

    return Scaffold(
      appBar: AppBar(title: Text('Share ${dayLabel(widget.day)}')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            chosen.isEmpty
                ? 'Nothing picked'
                : '${dayShareCounts(chosen)} · ${formatBytes(totalBytes(chosen))}',
            key: const ValueKey('share-day-summary'),
            style: text.titleMedium,
          ),
          const SizedBox(height: 2),
          Text(
            'Everything is picked. Tap anything to leave it out.',
            style: text.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          Row(
            children: [
              AppButton.tertiary(
                label: 'Select all',
                onPressed: () => setState(
                  () => _selected.addAll([
                    for (final i in _items)
                      if (!_missing(i)) i.id,
                  ]),
                ),
              ),
              AppButton.tertiary(
                label: 'Clear',
                onPressed: () => setState(_selected.clear),
              ),
            ],
          ),
          if (trips.isNotEmpty) ...[
            Text('Trips', style: text.titleSmall),
            for (final t in trips)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _selected.contains(t.id),
                onChanged: (_) => _toggle(t),
                title: Text(t.label),
                subtitle: Text(dayShareText(widget.day, [t]).split('\n').last),
              ),
            const SizedBox(height: 8),
          ],
          if (media.isNotEmpty) ...[
            Text('Photos, videos and voice notes', style: text.titleSmall),
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 112,
                mainAxisSpacing: 3,
                crossAxisSpacing: 3,
              ),
              itemCount: media.length,
              itemBuilder: (context, i) => _MediaTile(
                item: media[i],
                selected: _selected.contains(media[i].id),
                missing: _missing(media[i]),
                onTap: () => _toggle(media[i]),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Remove location from photos'),
              subtitle: const Text(
                'Photos are sent full size, without where they were taken. '
                'Videos keep it.',
              ),
              value: _removeLocation,
              onChanged: (v) => setState(() => _removeLocation = v),
            ),
          ],
          if (_message != null) ...[
            const SizedBox(height: 8),
            StatusBanner(kind: StatusKind.warning, title: _message!),
          ],
          StreamBuilder<DriveShareProgress>(
            stream: uploader.progress,
            initialData: uploader.last,
            builder: (context, snap) {
              final progress = snap.data;
              if (progress == null) return const SizedBox.shrink();
              return _DriveProgressCard(
                progress: progress,
                onPause: uploader.pause,
                onResume: () => unawaited(uploader.run()),
                onSendLink: () => _sendLink(progress.job),
                onCopy: () => Clipboard.setData(
                  ClipboardData(text: progress.job.link ?? ''),
                ),
              );
            },
          ),
          if (_sendingWay != null && _parts.length > 1) ...[
            const SizedBox(height: 12),
            _PartsCard(
              way: _sendingWay == _Way.telegram ? 'Telegram' : 'Quick Share',
              parts: _parts.length,
              next: _nextPart,
              busy: _busy,
              onNext: _sendNextPart,
            ),
          ],
          const SizedBox(height: 16),
          Text('How do you want to send it?', style: text.titleMedium),
          const SizedBox(height: 8),
          _WayTile(
            key: const ValueKey('share-day-drive'),
            icon: Icons.add_to_drive,
            title: 'Google Drive link',
            subtitle:
                'Best for big days: one link, full quality, any size. '
                'Use Wi-Fi; keep Tabi open while it uploads.',
            onTap: chosen.isEmpty || uploader.running ? null : _startDrive,
          ),
          _WayTile(
            key: const ValueKey('share-day-nearby'),
            icon: Icons.share_rounded,
            title: apple ? 'AirDrop (nearby)' : 'Quick Share or AirDrop (nearby)',
            subtitle: apple
                ? 'Phone to phone, no internet, very fast. Pick AirDrop in '
                      'the menu; Android phones with Quick Share show up too.'
                : 'Phone to phone, no internet, very fast. Pick Quick Share '
                      'in the menu. Friends with an iPhone show up there too '
                      'on phones that support it (they set AirDrop to '
                      '"Everyone for 10 minutes").',
            onTap: chosen.isEmpty || _busy
                ? null
                : () => _startIntentShare(_Way.nearby),
          ),
          _WayTile(
            key: const ValueKey('share-day-telegram'),
            icon: Icons.send_rounded,
            title: 'Telegram',
            subtitle: apple
                ? 'Pick Telegram in the menu, then a chat or a group. Files '
                      'over 2 GB are left out.'
                : _telegram == null
                ? 'Telegram isn\'t installed on this phone.'
                : 'To a chat or a group. Files over 2 GB are left out. '
                      'Telegram may shrink photos; the Drive link keeps '
                      'full quality.',
            onTap: chosen.isEmpty || _busy || (_telegram == null && !apple)
                ? null
                : () => _startIntentShare(_Way.telegram),
          ),
        ],
      ),
    );
  }
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({
    required this.item,
    required this.selected,
    required this.missing,
    required this.onTap,
  });

  final DayShareItem item;
  final bool selected;
  final bool missing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final kind = switch (item.kind) {
      DayShareKind.video => 'Video',
      DayShareKind.voiceNote => 'Voice note',
      _ => 'Photo',
    };
    final duration = item.durationSeconds;
    final caption = [
      if (duration != null && duration > 0)
        '${duration ~/ 60}:${(duration % 60).toString().padLeft(2, '0')}',
      if (!missing) formatBytes(item.bytes),
    ].join(' · ');
    return Semantics(
      button: true,
      selected: selected,
      label:
          '$kind ${item.label}${missing ? ', not on this phone' : ''}'
          '${selected ? ', picked' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (item.kind == DayShareKind.photo && !missing)
              Image.file(
                File(item.path!),
                fit: BoxFit.cover,
                cacheWidth: 240,
                errorBuilder: (_, _, _) =>
                    ColoredBox(color: colors.surfaceMuted),
              )
            else
              ColoredBox(
                color: colors.surfaceMuted,
                child: Icon(
                  missing
                      ? Icons.hide_image_outlined
                      : item.kind == DayShareKind.video
                      ? Icons.play_circle_outline_rounded
                      : Icons.mic_none_rounded,
                  color: colors.textSecondary,
                  size: 32,
                ),
              ),
            if (!selected) const ColoredBox(color: mediaUnselectedVeil),
            Positioned(
              right: 4,
              top: 4,
              child: Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : colors.textSecondary,
              ),
            ),
            if (caption.isNotEmpty || missing)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ColoredBox(
                  color: mediaScrim,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    child: Text(
                      missing ? 'Not on phone' : caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.labelSmall?.copyWith(color: mediaOnColor),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WayTile extends StatelessWidget {
  const _WayTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.card,
          side: BorderSide(color: colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          enabled: onTap != null,
          leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      ),
    );
  }
}

class _PartsCard extends StatelessWidget {
  const _PartsCard({
    required this.way,
    required this.parts,
    required this.next,
    required this.busy,
    required this.onNext,
  });

  final String way;
  final int parts;
  final int next;
  final bool busy;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final done = next >= parts;
    return StatusBanner(
      kind: done ? StatusKind.success : StatusKind.info,
      title: done
          ? 'All $parts parts sent to $way'
          : 'Sent $next of $parts parts to $way',
      message: done
          ? null
          : 'It goes in parts of $filesPerPart files so nothing gets stuck.',
      actionLabel: done ? null : 'Send part ${next + 1}',
      onAction: done || busy ? null : onNext,
    );
  }
}

class _DriveProgressCard extends StatelessWidget {
  const _DriveProgressCard({
    required this.progress,
    required this.onPause,
    required this.onResume,
    required this.onSendLink,
    required this.onCopy,
  });

  final DriveShareProgress progress;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onSendLink;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final job = progress.job;
    final text = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final finished = job.finished && !progress.running;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.card,
          side: BorderSide(color: colors.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                finished
                    ? 'Drive link ready · ${job.dayTitle}'
                    : progress.running
                    ? 'Uploading to Google Drive · ${job.dayTitle}'
                    : 'Drive upload paused · ${job.dayTitle}',
                style: text.titleSmall,
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: progress.fraction.clamp(0, 1)),
              const SizedBox(height: 6),
              Text(
                '${formatBytes(progress.sentBytes)} of '
                '${formatBytes(job.totalBytes)} · ${job.doneFiles} of '
                '${job.files.length} files',
                style: text.bodySmall?.copyWith(color: colors.textSecondary),
              ),
              if (progress.error != null) ...[
                const SizedBox(height: 6),
                Text(
                  progress.error!,
                  style: text.bodySmall?.copyWith(color: colors.danger),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (finished) ...[
                    AppButton(
                      label: 'Send link',
                      icon: Icons.ios_share_rounded,
                      onPressed: onSendLink,
                    ),
                    AppButton.secondary(label: 'Copy link', onPressed: onCopy),
                  ] else if (progress.running)
                    AppButton.secondary(label: 'Pause', onPressed: onPause)
                  else
                    AppButton(
                      label: progress.needsDrive ? 'Connect Drive' : 'Resume',
                      onPressed: onResume,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
