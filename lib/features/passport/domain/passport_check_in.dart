import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:latlong2/latlong.dart';

import 'passport_spot.dart';

/// How a stamp was verified.
enum CheckInMethod {
  /// Reached on a counted trip (GPS geofence and the live photo).
  gps,

  /// A partner spot's QR code, scanned on site.
  qr,

  /// A partner spot's NFC tag, tapped on site.
  nfc;

  static CheckInMethod parse(String? value) => switch (value) {
    'qr' => CheckInMethod.qr,
    'nfc' => CheckInMethod.nfc,
    _ => CheckInMethod.gps,
  };

  /// "✓ QR", "✓ NFC", or null for GPS.
  String? get mark => switch (this) {
    CheckInMethod.gps => null,
    CheckInMethod.qr => '✓ QR',
    CheckInMethod.nfc => '✓ NFC',
  };
}

/// A check-in at a partner spot's QR code or NFC tag, kept on the device.
class SpotCheckIn {
  const SpotCheckIn({
    required this.spotId,
    required this.at,
    required this.method,
  });

  final String spotId;
  final DateTime at;
  final CheckInMethod method;

  Map<String, Object?> toJson() => {
    'spotId': spotId,
    'at': at.toIso8601String(),
    'method': method.name,
  };

  static SpotCheckIn? fromJson(Object? json) {
    if (json is! Map) return null;
    final spotId = json['spotId'];
    final at = DateTime.tryParse(json['at'] as String? ?? '');
    if (spotId is! String || at == null) return null;
    return SpotCheckIn(
      spotId: spotId,
      at: at,
      method: CheckInMethod.parse(json['method'] as String?),
    );
  }
}

/// A partner's code: `tabi://checkin/<spotId>?k=<key>`.
typedef CheckInCode = ({String spotId, String key});

/// The code in a scanned QR or a tag's text, or null if it isn't a Tabi
/// check-in code.
CheckInCode? parseCheckInCode(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'tabi' || uri.host != 'checkin') {
    return null;
  }
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  final key = uri.queryParameters['k'];
  if (segments.length != 1 || key == null || key.isEmpty) return null;
  return (spotId: segments.single, key: key);
}

final _codePattern = RegExp(r'tabi://checkin/[A-Za-z0-9._~%/-]+\?k=[^\s\x00]+');

/// The first Tabi code in an NFC tag's record payloads (URI or text
/// records; the prefix bytes around the code don't matter).
String? findCheckInCode(Iterable<Uint8List> payloads) {
  for (final payload in payloads) {
    final text = latin1.decode(payload, allowInvalid: true);
    final match = _codePattern.firstMatch(text);
    if (match != null) return match.group(0);
  }
  return null;
}

/// What is stored for a partner spot: SHA-256 of "<spotId>:<key>", so the
/// app (and anyone reading it) can check a code but can't make one.
String checkInKeyHash(String spotId, String key) =>
    sha256.convert(utf8.encode('$spotId:$key')).toString();

/// GPS has to agree too: within the spot's geofence, or this much for a
/// small spot (phones are often 30–100 m off in old lanes).
const minCheckInMeters = 250.0;

double checkInMaxMeters(PassportSpot spot) =>
    math.max(spot.radiusM, minCheckInMeters);

enum CheckInProblem {
  notTabiCode,
  unknownSpot,
  notPartner,
  wrongCode,
  noLocation,
  tooFar,
}

extension CheckInProblemText on CheckInProblem {
  String get message => switch (this) {
    CheckInProblem.notTabiCode => "That isn't a Tabi check-in code.",
    CheckInProblem.unknownSpot =>
      "This code is for a spot your app doesn't know yet. Update Tabi and "
          'try again.',
    CheckInProblem.notPartner => "This spot doesn't have Tabi check-in.",
    CheckInProblem.wrongCode => "This code isn't valid for this spot.",
    CheckInProblem.noLocation =>
      'Tabi needs your location to check you in. Turn on location and try '
          'again.',
    CheckInProblem.tooFar => 'You need to be at the spot to check in.',
  };
}

/// The result of checking a code where the user is now.
class CheckInResult {
  const CheckInResult.ok(PassportSpot this.spot, {required this.meters})
    : problem = null;
  const CheckInResult.failed(this.problem, {this.spot, this.meters});

  final PassportSpot? spot;
  final CheckInProblem? problem;

  /// How far the user was from the spot, when known.
  final double? meters;

  bool get ok => problem == null;
}

/// Checks [raw] (a scanned QR or a tag's code) against the catalog and the
/// user's position [here]: a known partner spot, the right key, and close
/// enough.
CheckInResult evaluateCheckIn(
  String raw,
  List<PassportSpot> spots,
  LatLng? here,
) {
  final code = parseCheckInCode(raw);
  if (code == null) {
    return const CheckInResult.failed(CheckInProblem.notTabiCode);
  }

  PassportSpot? spot;
  for (final candidate in spots) {
    if (candidate.id == code.spotId) spot = candidate;
  }
  if (spot == null) {
    return const CheckInResult.failed(CheckInProblem.unknownSpot);
  }
  final hash = spot.checkInKeySha256;
  if (hash == null) {
    return CheckInResult.failed(CheckInProblem.notPartner, spot: spot);
  }
  if (checkInKeyHash(spot.id, code.key) != hash.toLowerCase()) {
    return CheckInResult.failed(CheckInProblem.wrongCode, spot: spot);
  }
  if (here == null) {
    return CheckInResult.failed(CheckInProblem.noLocation, spot: spot);
  }
  const distance = Distance();
  final meters = distance(here, spot.location);
  if (meters > checkInMaxMeters(spot)) {
    return CheckInResult.failed(
      CheckInProblem.tooFar,
      spot: spot,
      meters: meters,
    );
  }
  return CheckInResult.ok(spot, meters: meters);
}
