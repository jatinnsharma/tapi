import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// The picture at [url], kept on the phone after the first look: it shows at
/// once the next time, also with no signal in the hills, and saves data.
ImageProvider photoProvider(String url) =>
    kIsWeb ? NetworkImage(url) : CachedPhoto(url);

/// A Wikimedia picture at another of its standard widths (330, 500, 960 or
/// 1280): ".../960px-Name.jpg" becomes ".../500px-Name.jpg". Other links are
/// kept as they are.
String photoAtWidth(String url, int width) => url.contains('/thumb/')
    ? url.replaceFirst(RegExp(r'/\d+px-'), '/${width}px-')
    : url;

@immutable
class CachedPhoto extends ImageProvider<CachedPhoto> {
  const CachedPhoto(this.url);

  final String url;

  @override
  Future<CachedPhoto> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    CachedPhoto key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _load(decode),
    scale: 1,
    debugLabel: url,
  );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    try {
      final bytes = await PhotoStore.instance.read(url);
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      // Forget the failure, so the picture is tried again next time.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is CachedPhoto && other.url == url;

  @override
  int get hashCode => url.hashCode;

  @override
  String toString() => 'CachedPhoto("$url")';
}

/// Pictures in the phone's cache folder. The phone may empty that folder
/// when it runs short of space; [_maxBytes] keeps it small before that.
class PhotoStore {
  PhotoStore({Future<Directory> Function()? folder, this._client})
    : _folder = folder ?? getTemporaryDirectory;

  static PhotoStore instance = PhotoStore();

  static const _maxBytes = 120 * 1024 * 1024;

  final Future<Directory> Function() _folder;
  HttpClient? _client;
  Future<Directory?>? _ready;

  /// Being fetched now, so two cards with one picture ask once.
  final _running = <String, Future<Uint8List>>{};

  Future<Uint8List> read(String url) =>
      _running[url] ??= _read(url).whenComplete(() {
        // No arrow: whenComplete would wait for the future that remove
        // returns, which is this very one.
        _running.remove(url);
      });

  Future<Uint8List> _read(String url) async {
    final folder = await (_ready ??= _open());
    final file = folder == null
        ? null
        : File('${folder.path}/${fileNameFor(url)}');
    if (file != null && file.existsSync()) {
      final saved = await file.readAsBytes();
      if (saved.isNotEmpty) return saved;
    }
    final bytes = await _fetch(url);
    if (file != null) {
      // Written aside and moved, so a half-written file is never read.
      try {
        final part = File('${file.path}.part');
        await part.writeAsBytes(bytes, flush: true);
        await part.rename(file.path);
      } on FileSystemException {
        // No space: the picture still shows this time.
      }
    }
    return bytes;
  }

  Future<Uint8List> _fetch(String url) async {
    final client = _client ??= HttpClient()
      ..maxConnectionsPerHost = 4
      ..connectionTimeout = const Duration(seconds: 15);
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException('Photo: ${response.statusCode}', uri: Uri.parse(url));
    }
    final bytes = await consolidateHttpClientResponseBytes(response);
    if (bytes.isEmpty) throw HttpException('Empty photo', uri: Uri.parse(url));
    return bytes;
  }

  /// The photo folder, tidied once per run; null where there is none.
  Future<Directory?> _open() async {
    try {
      final folder = Directory('${(await _folder()).path}/photos');
      await folder.create(recursive: true);
      unawaited(_tidy(folder));
      return folder;
    } catch (_) {
      return null;
    }
  }

  Future<void> _tidy(Directory folder) async {
    try {
      final files = [
        await for (final f in folder.list())
          if (f is File) (file: f, stat: await f.stat()),
      ]..sort((a, b) => b.stat.modified.compareTo(a.stat.modified));
      var total = 0;
      for (final f in files) {
        total += f.stat.size;
        if (total > _maxBytes) await f.file.delete();
      }
    } on FileSystemException {
      // Another try next run.
    }
  }

  /// A short, safe file name for [url] (64-bit FNV-1a).
  @visibleForTesting
  static String fileNameFor(String url) {
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = (BigInt.one << 64) - BigInt.one;
    for (final unit in url.codeUnits) {
      hash = ((hash ^ BigInt.from(unit)) * prime) & mask;
    }
    return '${hash.toRadixString(16)}-${url.length}.img';
  }
}
