import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../album/data/drive_auth.dart';
import '../../album/data/drive_client.dart';
import '../domain/day_share.dart';
import '../domain/jpeg_location.dart';

/// One file of a day being sent to Google Drive.
class DriveShareFile {
  const DriveShareFile({
    required this.path,
    required this.name,
    required this.mimeType,
    required this.bytes,
    this.stripLocation = false,
    this.session,
    this.fileId,
  });

  final String path;
  final String name;
  final String mimeType;
  final int bytes;

  /// A JPEG sent without where it was taken (see [withoutLocation]).
  final bool stripLocation;

  /// The resumable upload under way, so a restart carries on from there.
  final String? session;

  /// Set once Drive has the whole file.
  final String? fileId;

  bool get done => fileId != null;

  DriveShareFile copyWith({String? session, String? fileId, bool clearSession = false}) =>
      DriveShareFile(
        path: path,
        name: name,
        mimeType: mimeType,
        bytes: bytes,
        stripLocation: stripLocation,
        session: clearSession ? null : session ?? this.session,
        fileId: fileId ?? this.fileId,
      );

  Map<String, Object?> toJson() => {
    'path': path,
    'name': name,
    'mime': mimeType,
    'bytes': bytes,
    'strip': stripLocation,
    'session': session,
    'fileId': fileId,
  };

  factory DriveShareFile.fromJson(Map<String, Object?> j) => DriveShareFile(
    path: j['path']! as String,
    name: j['name']! as String,
    mimeType: j['mime']! as String,
    bytes: (j['bytes']! as num).toInt(),
    stripLocation: j['strip'] == true,
    session: j['session'] as String?,
    fileId: j['fileId'] as String?,
  );
}

/// A day's photos, videos and trip details going into one Drive folder
/// that anyone with the link can open. Kept on the phone, so if the app is
/// closed or the connection drops, Resume carries on without sending the
/// finished files again.
class DriveShareJob {
  const DriveShareJob({
    required this.dayTitle,
    required this.message,
    required this.files,
    this.folderId,
    this.detailsDone = false,
  });

  /// "Fri 11 Dec 2026": also the folder's name ("Tabi · Fri 11 Dec 2026").
  final String dayTitle;

  /// The trip details, sent as "Trip details.txt" and with the link.
  final String message;
  final List<DriveShareFile> files;
  final String? folderId;
  final bool detailsDone;

  String? get link =>
      folderId == null ? null : DriveClient.folderLink(folderId!);

  int get totalBytes => files.fold(0, (s, f) => s + f.bytes);
  int get doneBytes =>
      files.where((f) => f.done).fold(0, (s, f) => s + f.bytes);
  int get doneFiles => files.where((f) => f.done).length;
  bool get finished => folderId != null && detailsDone && files.every((f) => f.done);

  DriveShareJob copyWith({
    List<DriveShareFile>? files,
    String? folderId,
    bool? detailsDone,
  }) => DriveShareJob(
    dayTitle: dayTitle,
    message: message,
    files: files ?? this.files,
    folderId: folderId ?? this.folderId,
    detailsDone: detailsDone ?? this.detailsDone,
  );

  Map<String, Object?> toJson() => {
    'day': dayTitle,
    'message': message,
    'folderId': folderId,
    'detailsDone': detailsDone,
    'files': [for (final f in files) f.toJson()],
  };

  factory DriveShareJob.fromJson(Map<String, Object?> j) => DriveShareJob(
    dayTitle: j['day']! as String,
    message: j['message']! as String,
    folderId: j['folderId'] as String?,
    detailsDone: j['detailsDone'] == true,
    files: [
      for (final f in (j['files']! as List).cast<Map<String, Object?>>())
        DriveShareFile.fromJson(f),
    ],
  );

  /// A job for the chosen items of [day].
  factory DriveShareJob.forDay(
    DateTime day,
    List<DayShareItem> chosen, {
    required bool removeLocation,
  }) => DriveShareJob(
    dayTitle: dayLabel(day),
    message: dayShareText(day, chosen),
    files: [
      for (final i in chosen.where((i) => i.isFile))
        DriveShareFile(
          path: i.path!,
          name: i.sendName,
          mimeType: i.mimeType,
          bytes: i.bytes,
          stripLocation: removeLocation && i.mimeType == 'image/jpeg',
        ),
    ],
  );
}

/// Where the one Drive share in progress is kept.
abstract class DriveShareStore {
  Future<DriveShareJob?> load();
  Future<void> save(DriveShareJob job);
  Future<void> clear();
}

class PrefsDriveShareStore implements DriveShareStore {
  static const _key = 'day_share_drive_job';

  @override
  Future<DriveShareJob?> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return null;
    try {
      return DriveShareJob.fromJson(
        (jsonDecode(raw) as Map).cast<String, Object?>(),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(DriveShareJob job) async => (await SharedPreferences.getInstance())
      .setString(_key, jsonEncode(job.toJson()));

  @override
  Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(_key);
}

/// How the Drive share is going, for the screen.
class DriveShareProgress {
  const DriveShareProgress({
    required this.job,
    this.sentBytes = 0,
    this.running = false,
    this.error,
    this.needsDrive = false,
  });

  final DriveShareJob job;

  /// Bytes on Drive, counting the file being sent right now.
  final int sentBytes;
  final bool running;
  final String? error;

  /// Drive isn't connected (or isn't set up in this build).
  final bool needsDrive;

  double get fraction =>
      job.totalBytes == 0 ? (job.finished ? 1 : 0) : sentBytes / job.totalBytes;
}

/// Sends a [DriveShareJob] to Drive in 8 MB pieces, read straight from the
/// file (a 4 GB video never sits in memory), saving where it got to after
/// each piece.
class DriveDayUploader {
  DriveDayUploader({
    required this.auth,
    required this.driveFor,
    required this.store,
    this.chunkBytes = defaultChunk,
    Future<Uint8List> Function(String path)? readAll,
    Stream<List<int>> Function(String path, int from, int to)? readRange,
  }) : _readAll = readAll ?? ((path) => File(path).readAsBytes()),
       _readRange =
           readRange ?? ((path, from, to) => File(path).openRead(from, to));

  /// Drive wants pieces in multiples of 256 KB.
  static const defaultChunk = 32 * 256 * 1024; // 8 MB

  final DriveAuth auth;
  final DriveClient Function(Future<String> Function() token) driveFor;
  final DriveShareStore store;
  final int chunkBytes;
  final Future<Uint8List> Function(String path) _readAll;
  final Stream<List<int>> Function(String path, int from, int to) _readRange;

  final _progress = StreamController<DriveShareProgress>.broadcast();
  Stream<DriveShareProgress> get progress => _progress.stream;
  DriveShareProgress? last;
  CancelToken? _cancel;

  bool get running => last?.running ?? false;

  void _emit(DriveShareProgress p) {
    last = p;
    if (!_progress.isClosed) _progress.add(p);
  }

  /// Shows the saved share (from before the app was closed), if any.
  Future<void> restore() async {
    if (last != null) return;
    final saved = await store.load();
    if (saved != null && last == null) {
      _emit(DriveShareProgress(job: saved, sentBytes: saved.doneBytes));
    }
  }

  /// Stops after the piece being sent (Resume carries on from there).
  void pause() => _cancel?.cancel('paused');

  /// Starts [job], or carries on with the saved one when [job] is null.
  /// Asks to connect Drive only when [interactive] (a button tap).
  Future<DriveShareJob?> run({DriveShareJob? job, bool interactive = true}) async {
    if (running) return last?.job;
    final loaded = job ?? await store.load();
    if (loaded == null) return null;
    var current = loaded;
    await store.save(current);
    _emit(DriveShareProgress(job: current, sentBytes: current.doneBytes, running: true));

    String? token;
    try {
      token = await auth.token(interactive: interactive);
    } catch (_) {
      token = null;
    }
    if (token == null) {
      _emit(DriveShareProgress(
        job: current,
        sentBytes: current.doneBytes,
        needsDrive: true,
        error: 'Connect Google Drive to send a link.',
      ));
      return current;
    }
    final accessToken = token;
    final drive = driveFor(() async => accessToken);
    final cancel = _cancel = CancelToken();
    try {
      var folderId = current.folderId;
      if (folderId == null) {
        folderId = await drive.createFolder('Tabi · ${current.dayTitle}');
        await drive.shareByLink(folderId);
        current = current.copyWith(folderId: folderId);
        await store.save(current);
      }
      if (!current.detailsDone) {
        final text = Uint8List.fromList(utf8.encode(current.message));
        await _sendBytes(drive, folderId, 'Trip details.txt', 'text/plain', text, cancel);
        current = current.copyWith(detailsDone: true);
        await store.save(current);
      }
      for (var k = 0; k < current.files.length; k++) {
        if (current.files[k].done) continue;
        final before = current.doneBytes;
        final updated = await _sendFile(
          drive,
          current,
          k,
          cancel,
          (sent) => _emit(DriveShareProgress(
            job: current,
            sentBytes: before + sent,
            running: true,
          )),
          (saved) async {
            current = saved;
            await store.save(saved);
          },
        );
        current = updated;
        await store.save(updated);
        _emit(DriveShareProgress(job: updated, sentBytes: updated.doneBytes, running: true));
      }
      _emit(DriveShareProgress(job: current, sentBytes: current.totalBytes));
      return current;
    } on DriveAuthException {
      await auth.invalidate(accessToken);
      _emit(DriveShareProgress(
        job: current,
        sentBytes: current.doneBytes,
        needsDrive: true,
        error: 'Connect Google Drive again, then tap Resume.',
      ));
    } on DriveException catch (e) {
      _emit(DriveShareProgress(
        job: current,
        sentBytes: current.doneBytes,
        error: cancel.isCancelled ? null : '${e.message} Tap Resume to carry on.',
      ));
    } on FileSystemException {
      _emit(DriveShareProgress(
        job: current,
        sentBytes: current.doneBytes,
        error: 'A file is no longer on this phone. Untick it and try again.',
      ));
    }
    return current;
  }

  /// Forgets the saved share (the folder already made stays in Drive).
  Future<void> discard() async {
    pause();
    last = null;
    await store.clear();
  }

  Future<String> _sendBytes(
    DriveClient drive,
    String folderId,
    String name,
    String mime,
    Uint8List bytes,
    CancelToken cancel,
  ) async {
    final session = await drive.startResumable(
      folderId: folderId,
      name: name,
      mimeType: mime,
      size: bytes.length,
    );
    var from = 0;
    var stalls = 0;
    while (true) {
      final to = (from + chunkBytes).clamp(0, bytes.length);
      var received = to;
      final id = await drive.sendPart(
        sessionUrl: session,
        data: Stream.value(bytes.sublist(from, to)),
        from: from,
        length: to - from,
        total: bytes.length,
        cancel: cancel,
        onDone: (r) => received = r,
      );
      if (id != null) return id;
      stalls = received > from ? 0 : stalls + 1;
      if (stalls >= 3) throw const DriveRateLimitException();
      from = received;
    }
  }

  Future<DriveShareJob> _sendFile(
    DriveClient drive,
    DriveShareJob job,
    int index,
    CancelToken cancel,
    void Function(int sent) onSent,
    Future<void> Function(DriveShareJob saved) onSession,
  ) async {
    var f = job.files[index];
    DriveShareJob withFile(DriveShareFile g) =>
        job.copyWith(files: [...job.files]..[index] = g);

    // A photo without its location is small: clean it in memory.
    if (f.stripLocation) {
      final raw = await _readAll(f.path);
      final clean = withoutLocation(raw) ?? raw;
      final id = await _sendBytes(drive, job.folderId!, f.name, f.mimeType, clean, cancel);
      onSent(f.bytes);
      return withFile(f.copyWith(fileId: id, clearSession: true));
    }

    final total = f.bytes;
    var from = 0;
    if (f.session != null) {
      try {
        String? finishedId;
        from = await drive.resumeOffset(
          sessionUrl: f.session!,
          total: total,
          fileId: (id) => finishedId = id,
        );
        if (finishedId != null) {
          return withFile(f.copyWith(fileId: finishedId, clearSession: true));
        }
      } on DriveNotFoundException {
        f = f.copyWith(clearSession: true); // expired: start again
      }
    }
    if (f.session == null) {
      final session = await drive.startResumable(
        folderId: job.folderId!,
        name: f.name,
        mimeType: f.mimeType,
        size: total,
      );
      f = f.copyWith(session: session);
      await onSession(withFile(f));
      from = 0;
    }
    var stalls = 0;
    while (true) {
      final to = (from + chunkBytes).clamp(0, total);
      var received = to;
      final start = from;
      final id = await drive.sendPart(
        sessionUrl: f.session!,
        data: _readRange(f.path, from, to),
        from: from,
        length: to - from,
        total: total,
        cancel: cancel,
        onProgress: (sent) => onSent(start + sent),
        onDone: (r) => received = r,
      );
      if (id != null) {
        return withFile(f.copyWith(fileId: id, clearSession: true));
      }
      stalls = received > from ? 0 : stalls + 1;
      if (stalls >= 3) throw const DriveRateLimitException();
      from = received;
      onSent(from);
    }
  }
}

final driveDayUploaderProvider = Provider<DriveDayUploader>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      sendTimeout: const Duration(minutes: 5),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );
  return DriveDayUploader(
    auth: ref.watch(driveAuthProvider),
    driveFor: (token) => DriveClient(dio, token),
    store: PrefsDriveShareStore(),
  );
});
