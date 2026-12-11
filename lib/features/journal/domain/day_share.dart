import 'package:path/path.dart' as p;

import '../../memories/domain/memory_model.dart';
import '../../tracking/domain/adventure_session.dart';
import 'calendar_month.dart';

/// What one thing in "Share this day" is.
enum DayShareKind { trip, photo, video, voiceNote }

/// One trip, photo, video or voice note from a calendar day, as it can be
/// shared. Files are sent as they are on the phone (never copied whole),
/// so a day of 30–40 GB is fine.
class DayShareItem {
  const DayShareItem({
    required this.id,
    required this.kind,
    required this.label,
    this.path,
    this.bytes = 0,
    this.takenAt,
    this.durationSeconds,
    this.trip,
  });

  final String id;
  final DayShareKind kind;

  /// "Morning walk to Sukhna Lake", or the file's time ("10:42 AM").
  final String label;

  /// The file on the phone; null for a trip (shared as text).
  final String? path;

  /// File size, 0 when unknown or for a trip.
  final int bytes;
  final DateTime? takenAt;
  final int? durationSeconds;
  final AdventureSession? trip;

  bool get isFile => path != null;

  /// For Android's share intent and Drive.
  String get mimeType => switch (kind) {
    DayShareKind.trip => 'text/plain',
    DayShareKind.photo => _imageMime(path),
    DayShareKind.video => _videoMime(path),
    DayShareKind.voiceNote => _audioMime(path),
  };

  /// The file's name when sent: "Tabi 11 Dec 2026 10-42-07.jpg".
  String get sendName {
    final t = (takenAt ?? DateTime(2000)).toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final ext = path == null ? '.txt' : p.extension(path!).toLowerCase();
    // A bit of the id, so two photos in the same second get different names.
    final tail = id.split(':').last.replaceAll(RegExp('[^A-Za-z0-9]'), '');
    final suffix = tail.length > 4 ? tail.substring(tail.length - 4) : tail;
    return 'Tabi ${t.day} ${monthShort[t.month - 1]} ${t.year} '
        '${two(t.hour)}-${two(t.minute)}-${two(t.second)}'
        '${suffix.isEmpty ? '' : ' $suffix'}$ext';
  }
}

const monthShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _weekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _imageMime(String? path) => switch (p.extension(path ?? '').toLowerCase()) {
  '.png' => 'image/png',
  '.heic' || '.heif' => 'image/heic',
  '.webp' => 'image/webp',
  _ => 'image/jpeg',
};

String _videoMime(String? path) => switch (p.extension(path ?? '').toLowerCase()) {
  '.mov' => 'video/quicktime',
  '.webm' => 'video/webm',
  '.3gp' => 'video/3gpp',
  _ => 'video/mp4',
};

String _audioMime(String? path) => switch (p.extension(path ?? '').toLowerCase()) {
  '.aac' => 'audio/aac',
  '.mp3' => 'audio/mpeg',
  '.wav' => 'audio/wav',
  '.ogg' || '.opus' => 'audio/ogg',
  _ => 'audio/mp4',
};

/// "10:42 AM".
String clockLabel(DateTime t) {
  final l = t.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  return '$h:${l.minute.toString().padLeft(2, '0')} '
      '${l.hour < 12 ? 'AM' : 'PM'}';
}

/// "Fri 11 Dec 2026".
String dayLabel(DateTime day) =>
    '${_weekdayShort[day.weekday - 1]} ${day.day} '
    '${monthShort[day.month - 1]} ${day.year}';

/// "820 KB", "1.4 GB".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024;
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  final digits = value >= 100 || i == 0 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[i]}';
}

String _km(double meters) => meters < 1000
    ? '${meters.round()} m'
    : '${(meters / 1000).toStringAsFixed(1)} km';

/// Everything on a calendar day that can be shared: the trips first, then
/// photos, videos and voice notes in the order they were made. [sizeOf]
/// gives a file's size (0 when it's gone); discarded trips never get here.
List<DayShareItem> dayShareItems(
  DayActivity activity, {
  required int Function(String path) sizeOf,
}) => [
  for (final t in activity.trips)
    DayShareItem(
      id: 'trip:${t.id}',
      kind: DayShareKind.trip,
      label: t.title,
      takenAt: t.startedAt,
      trip: t,
    ),
  for (final m in activity.memories)
    DayShareItem(
      id: 'memory:${m.id}',
      kind: switch (m.type) {
        MemoryType.photo => DayShareKind.photo,
        MemoryType.video => DayShareKind.video,
        MemoryType.voiceNote => DayShareKind.voiceNote,
      },
      label: (m.caption ?? '').trim().isNotEmpty
          ? m.caption!.trim()
          : clockLabel(m.timestamp),
      path: m.filePath,
      bytes: sizeOf(m.filePath),
      takenAt: m.timestamp,
      durationSeconds: m.durationSeconds,
    ),
];

/// "2 trips · 34 photos · 6 videos · 1 voice note".
String dayShareCounts(Iterable<DayShareItem> items) {
  final counts = <DayShareKind, int>{};
  for (final i in items) {
    counts[i.kind] = (counts[i.kind] ?? 0) + 1;
  }
  String part(DayShareKind k, String one, String many) {
    final n = counts[k] ?? 0;
    return n == 0 ? '' : '$n ${n == 1 ? one : many}';
  }

  return [
    part(DayShareKind.trip, 'trip', 'trips'),
    part(DayShareKind.photo, 'photo', 'photos'),
    part(DayShareKind.video, 'video', 'videos'),
    part(DayShareKind.voiceNote, 'voice note', 'voice notes'),
  ].where((s) => s.isNotEmpty).join(' · ');
}

int totalBytes(Iterable<DayShareItem> items) =>
    items.fold(0, (sum, i) => sum + i.bytes);

/// The day as a short message: the date, each chosen trip with its time and
/// distances, and what else is attached. Sent as the message text, and as
/// "Trip details.txt" in the Drive folder.
String dayShareText(DateTime day, List<DayShareItem> chosen) {
  final lines = <String>['${dayLabel(day)} · from Tabi'];
  for (final item in chosen.where((i) => i.kind == DayShareKind.trip)) {
    final t = item.trip!;
    final time = t.endedAt == null
        ? clockLabel(t.startedAt)
        : '${clockLabel(t.startedAt)} – ${clockLabel(t.endedAt!)}';
    final parts = <String>[
      time,
      if (t.trekMeters > 0) 'walked ${_km(t.trekMeters)}',
      if (t.journeyMeters > 0) 'travelled ${_km(t.journeyMeters)}',
      if (t.steps > 0) '${t.steps} steps',
    ];
    lines.add('• ${t.title}: ${parts.join(', ')}');
  }
  final media = dayShareCounts(
    chosen.where((i) => i.kind != DayShareKind.trip),
  );
  if (media.isNotEmpty) lines.add(media);
  return lines.join('\n');
}

/// Telegram takes files up to 2 GB each (4 GB with Premium).
const telegramMaxFileBytes = 2 * 1024 * 1024 * 1024;

/// How many files go to another app in one go. A few hundred is fine for
/// Android, but smaller parts are easier to follow and to resend.
const filesPerPart = 100;

/// The chosen files split into parts of at most [perPart], in order, with
/// anything over [maxFileBytes] left out (Telegram's limit).
({List<List<DayShareItem>> parts, List<DayShareItem> tooBig}) splitForSending(
  List<DayShareItem> chosen, {
  int perPart = filesPerPart,
  int? maxFileBytes,
}) {
  final tooBig = <DayShareItem>[];
  final files = <DayShareItem>[];
  for (final i in chosen) {
    if (!i.isFile) continue;
    if (maxFileBytes != null && i.bytes > maxFileBytes) {
      tooBig.add(i);
    } else {
      files.add(i);
    }
  }
  return (
    parts: [
      for (var s = 0; s < files.length; s += perPart)
        files.sublist(s, (s + perPart).clamp(0, files.length)),
    ],
    tooBig: tooBig,
  );
}
