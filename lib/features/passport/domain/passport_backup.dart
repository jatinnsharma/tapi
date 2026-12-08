import 'passport_check_in.dart';

/// Everything about the passport that lives only on the phone, for the
/// owner's backup (`passports/{uid}`). Stamps themselves are worked out
/// from trips, so they are not in it.
class PassportBackup {
  const PassportBackup({
    this.checkIns = const [],
    this.spotChoices = const {},
    this.number,
    this.issuedOn,
    this.seenKeys,
  });

  final List<SpotCheckIn> checkIns;
  final Map<String, String> spotChoices;
  final String? number;
  final DateTime? issuedOn;

  /// Null when this phone has never shown the passport.
  final Set<String>? seenKeys;

  /// Firestore fields, without `updatedAt` (the repository adds the server
  /// time).
  Map<String, Object?> toMap() => {
    'checkIns': [for (final checkIn in checkIns) checkIn.toJson()],
    'spotChoices': spotChoices,
    'number': number,
    'issuedOn': issuedOn?.toIso8601String(),
    'seenKeys': (seenKeys ?? const <String>{}).toList()..sort(),
  };

  /// Lenient: a damaged backup loses only what is damaged.
  factory PassportBackup.fromMap(Map<String, Object?> map) {
    final checkIns = map['checkIns'];
    final choices = map['spotChoices'];
    final seen = map['seenKeys'];
    return PassportBackup(
      checkIns: [
        if (checkIns is List)
          for (final checkIn in checkIns) ?SpotCheckIn.fromJson(checkIn),
      ],
      spotChoices: {
        if (choices is Map)
          for (final entry in choices.entries)
            if (entry.key is String && entry.value is String)
              entry.key as String: entry.value as String,
      },
      number: map['number'] is String ? map['number'] as String : null,
      issuedOn: DateTime.tryParse(map['issuedOn'] as String? ?? ''),
      seenKeys: seen is List ? {...seen.whereType<String>()} : null,
    );
  }

  /// This phone's passport merged with the backup: every check-in from
  /// either (one per spot per day), answers from both (this phone's win),
  /// the original passport number and issue date (the backup's, if it has
  /// them), and every stamp seen on either phone.
  PassportBackup mergedWith(PassportBackup remote) {
    final merged = <String, SpotCheckIn>{};
    for (final checkIn in [...remote.checkIns, ...checkIns]) {
      final day = checkIn.at;
      final key = '${checkIn.spotId}|${day.year}-${day.month}-${day.day}';
      final existing = merged[key];
      if (existing == null ||
          checkIn.method.strength > existing.method.strength) {
        merged[key] = checkIn;
      }
    }
    final keepRemoteIdentity = remote.number != null;
    final seen = seenKeys == null && remote.seenKeys == null
        ? null
        : {...?remote.seenKeys, ...?seenKeys};
    return PassportBackup(
      checkIns: merged.values.toList()..sort((a, b) => a.at.compareTo(b.at)),
      spotChoices: {...remote.spotChoices, ...spotChoices},
      number: keepRemoteIdentity ? remote.number : number,
      issuedOn: keepRemoteIdentity ? remote.issuedOn ?? issuedOn : issuedOn,
      seenKeys: seen,
    );
  }
}
