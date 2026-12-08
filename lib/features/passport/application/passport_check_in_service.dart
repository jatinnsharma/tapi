import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/location_service.dart';
import '../data/passport_catalog_repository.dart';
import '../data/passport_local_store.dart';
import '../data/photo_location.dart';
import '../domain/passport_check_in.dart';
import 'passport_backup_service.dart';

/// Checks the user in at a partner spot from its QR code or NFC tag. The code
/// must be the spot's own (checked against its hash) and the phone must be
/// there (GPS). Works offline: the check-in is kept on the device.
class PassportCheckInService {
  PassportCheckInService(this._ref);

  final Ref _ref;

  Future<CheckInResult> checkIn(String raw, CheckInMethod method) async {
    final catalog = await _ref.read(passportCatalogProvider.future);
    // Everything but the location first, so a stray code doesn't ask for it.
    final first = evaluateCheckIn(raw, catalog.spots, null);
    if (first.problem != CheckInProblem.noLocation) return first;

    final here = await _ref.read(locationServiceProvider).getCurrentLocation();
    final result = evaluateCheckIn(raw, catalog.spots, here);
    final spot = result.spot;
    if (result.ok && spot != null) {
      final store = _ref.read(passportLocalStoreProvider);
      await store.addCheckIn(
        SpotCheckIn(spotId: spot.id, at: DateTime.now(), method: method),
      );
      _ref.invalidate(passportCheckInsProvider);
      unawaited(_ref.read(passportBackupServiceProvider).sync());
    }
    return result;
  }

  /// Stamps the spot a photo was taken at, dated when it was taken, from the
  /// photo's own metadata (no live location needed: it can be an old trip).
  Future<CheckInResult> checkInWithPhoto(Uint8List bytes) async {
    final catalog = await _ref.read(passportCatalogProvider.future);
    final fix = readPhotoFix(bytes);
    final result = evaluatePhotoCheckIn(
      readable: fix != null,
      at: fix?.at,
      takenAt: fix?.takenAt,
      spots: catalog.spots,
      now: DateTime.now(),
    );
    final spot = result.spot;
    final takenAt = fix?.takenAt;
    if (result.ok && spot != null && takenAt != null) {
      final store = _ref.read(passportLocalStoreProvider);
      await store.addCheckIn(
        SpotCheckIn(spotId: spot.id, at: takenAt, method: CheckInMethod.photo),
      );
      _ref.invalidate(passportCheckInsProvider);
      unawaited(_ref.read(passportBackupServiceProvider).sync());
    }
    return result;
  }
}

final passportCheckInServiceProvider = Provider<PassportCheckInService>(
  PassportCheckInService.new,
);
