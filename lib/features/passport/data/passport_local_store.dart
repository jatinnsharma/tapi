import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The passport's own details on the profile page.
class PassportIdentity {
  const PassportIdentity({required this.number, required this.issuedOn});

  /// "T4821937": a letter and seven digits, like a real passport.
  final String number;

  /// The day the passport was first opened.
  final DateTime issuedOn;
}

/// What the passport keeps on the device: its number and issue date, and
/// which stamps the user has already seen stamped (so each stamp moment
/// plays once).
class PassportLocalStore {
  static const _seenKey = 'passport.seenStampKeys';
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

final passportIdentityProvider = FutureProvider<PassportIdentity>(
  (ref) => ref.watch(passportLocalStoreProvider).identity(),
);
