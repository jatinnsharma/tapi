import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/passport_backup.dart';
import '../domain/passport_check_in.dart';

/// The passport's own details on the profile page.
class PassportIdentity {
  const PassportIdentity({required this.number, required this.issuedOn});

  /// "T4821937": a letter and seven digits, like a real passport.
  final String number;

  /// The day the passport was first opened.
  final DateTime issuedOn;
}

/// What the passport keeps on the device: its number and issue date, which
/// stamps the user has already seen stamped (so each stamp moment plays
/// once), and QR / NFC check-ins at partner spots (kept offline; they reach
/// friends through the shared passport).
class PassportLocalStore {
  static const _seenKey = 'passport.seenStampKeys';
  static const _checkInsKey = 'passport.checkIns';
  static const _choicesKey = 'passport.spotChoices';
  static const _numberKey = 'passport.number';
  static const _issuedKey = 'passport.issuedOn';

  /// The stamp keys already shown, or null before the passport has ever
  /// been checked on this device.
  Future<Set<String>?> seenKeys() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_seenKey)?.toSet();
  }

  Future<void> markSeen(Iterable<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    final seen = {...?prefs.getStringList(_seenKey), ...keys};
    await prefs.setStringList(_seenKey, seen.toList()..sort());
  }

  Future<List<SpotCheckIn>> checkIns() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final raw in prefs.getStringList(_checkInsKey) ?? const <String>[])
        ?_decode(raw),
    ];
  }

  /// Saves a check-in. One per spot per day: a second scan the same day
  /// changes nothing. Returns whether it was new.
  Future<bool> addCheckIn(SpotCheckIn checkIn) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_checkInsKey) ?? const <String>[];
    final duplicate = saved.map(_decode).any(
      (other) =>
          other != null &&
          other.spotId == checkIn.spotId &&
          DateUtils.isSameDay(other.at, checkIn.at),
    );
    if (duplicate) return false;
    await prefs.setStringList(_checkInsKey, [
      ...saved,
      jsonEncode(checkIn.toJson()),
    ]);
    return true;
  }

  static SpotCheckIn? _decode(String raw) {
    try {
      return SpotCheckIn.fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  /// The user's answers to "which spot were you at?": visit key → spot id.
  Future<Map<String, String>> spotChoices() async {
    final prefs = await SharedPreferences.getInstance();
    return _decodeChoices(prefs.getString(_choicesKey));
  }

  Future<void> saveSpotChoice(String visitKey, String spotId) async {
    final prefs = await SharedPreferences.getInstance();
    final choices = _decodeChoices(prefs.getString(_choicesKey));
    choices[visitKey] = spotId;
    await prefs.setString(_choicesKey, jsonEncode(choices));
  }

  static Map<String, String> _decodeChoices(String? raw) {
    if (raw == null) return {};
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return {};
      return {
        for (final entry in map.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    } catch (_) {
      return {};
    }
  }

  /// Everything to back up from this phone.
  Future<PassportBackup> backup() async {
    final prefs = await SharedPreferences.getInstance();
    return PassportBackup(
      checkIns: await checkIns(),
      spotChoices: _decodeChoices(prefs.getString(_choicesKey)),
      number: prefs.getString(_numberKey),
      issuedOn: DateTime.tryParse(prefs.getString(_issuedKey) ?? ''),
      seenKeys: prefs.getStringList(_seenKey)?.toSet(),
    );
  }

  /// Replaces this phone's copy with [backup] (already merged with it).
  Future<void> restore(PassportBackup backup) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_checkInsKey, [
      for (final checkIn in backup.checkIns) jsonEncode(checkIn.toJson()),
    ]);
    await prefs.setString(_choicesKey, jsonEncode(backup.spotChoices));
    final number = backup.number;
    if (number != null) await prefs.setString(_numberKey, number);
    final issuedOn = backup.issuedOn;
    if (issuedOn != null) {
      await prefs.setString(_issuedKey, issuedOn.toIso8601String());
    }
    final seen = backup.seenKeys;
    if (seen != null) {
      await prefs.setStringList(_seenKey, seen.toList()..sort());
    }
  }

  /// The passport number and issue date, created the first time.
  Future<PassportIdentity> identity() async {
    final prefs = await SharedPreferences.getInstance();
    var number = prefs.getString(_numberKey);
    if (number == null) {
      final random = Random.secure();
      final digits = List.generate(7, (_) => random.nextInt(10)).join();
      number = 'T$digits';
      await prefs.setString(_numberKey, number);
    }
    var issuedOn = DateTime.tryParse(prefs.getString(_issuedKey) ?? '');
    if (issuedOn == null) {
      final now = DateTime.now();
      issuedOn = DateTime(now.year, now.month, now.day);
      await prefs.setString(_issuedKey, issuedOn.toIso8601String());
    }
    return PassportIdentity(number: number, issuedOn: issuedOn);
  }
}

final passportLocalStoreProvider = Provider<PassportLocalStore>(
  (ref) => PassportLocalStore(),
);

final passportCheckInsProvider = FutureProvider<List<SpotCheckIn>>(
  (ref) => ref.watch(passportLocalStoreProvider).checkIns(),
);

final passportSpotChoicesProvider = FutureProvider<Map<String, String>>(
  (ref) => ref.watch(passportLocalStoreProvider).spotChoices(),
);

final passportIdentityProvider = FutureProvider<PassportIdentity>(
  (ref) => ref.watch(passportLocalStoreProvider).identity(),
);
