import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Telegram's Android apps, the main one first.
const telegramPackages = [
  'org.telegram.messenger',
  'org.telegram.messenger.web',
  'org.thunderdog.challegram',
];

/// Hands files to another app (Quick Share, Telegram...) straight from
/// where they are on the phone. Unlike the usual share sheet, nothing is
/// copied first, so a day of 30–40 GB is fine.
abstract class ShareIntents {
  /// The first of [packages] that's installed, or null.
  Future<String?> installed(List<String> packages);

  /// Opens [package] with the files, or the phone's share menu (where Quick
  /// Share is) when [package] is null.
  Future<void> send({
    required List<String> paths,
    required String mimeType,
    String? text,
    String? package,
    String title = 'Share',
  });
}

class ChannelShareIntents implements ShareIntents {
  static const _channel = MethodChannel('tabi/day_share');

  @override
  Future<String?> installed(List<String> packages) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('installed', {
        'packages': packages,
      });
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> send({
    required List<String> paths,
    required String mimeType,
    String? text,
    String? package,
    String title = 'Share',
  }) async {
    // iPhone and iPad: the system share sheet, where AirDrop and Telegram
    // are (there's no way to open one app directly).
    if (!Platform.isAndroid) {
      await SharePlus.instance.share(
        ShareParams(
          files: [for (final path in paths) XFile(path)],
          text: text,
        ),
      );
      return;
    }
    await _channel.invokeMethod<bool>('send', {
    'paths': paths,
    'mimeType': mimeType,
    'text': text,
    'package': package,
    'title': title,
    });
  }
}

final shareIntentsProvider = Provider<ShareIntents>(
  (ref) => ChannelShareIntents(),
);

/// One MIME type for a set of files: "image/*" when all are photos, "*/*"
/// when they're mixed.
String commonMimeType(Iterable<String> types) {
  final list = types.toSet();
  if (list.isEmpty) return '*/*';
  if (list.length == 1) return list.first;
  final families = list.map((t) => t.split('/').first).toSet();
  return families.length == 1 ? '${families.first}/*' : '*/*';
}
