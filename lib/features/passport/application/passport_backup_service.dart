import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_status.dart';
import '../../auth/application/auth_service.dart';
import '../../social/data/social_repository.dart';
import '../data/passport_local_store.dart';
import '../domain/passport_backup.dart';

/// Keeps the owner's passport backup (`passports/{uid}`) and this phone in
/// step: pulls the backup, merges it with this phone's copy, saves the
/// result on both. Offline, Firestore queues the write and sends it when
/// the phone is back online; a new phone gets its check-ins, answers and
/// passport number back on sign-in. Best effort: failures change nothing.
class PassportBackupService {
  PassportBackupService(this._ref);

  final Ref _ref;
  Future<void>? _running;

  Future<void> sync() {
    final running = _running;
    if (running != null) return running;
    final future = _sync().whenComplete(() => _running = null);
    _running = future;
    return future;
  }

  Future<void> _sync() async {
    try {
      if (!_ref.read(firebaseReadyProvider)) return;
      final uid = _ref.read(firebaseAuthProvider).currentUser?.uid;
      if (uid == null) return;
      final doc = _ref.read(firestoreProvider).collection('passports').doc(uid);
      final store = _ref.read(passportLocalStoreProvider);

      final local = await store.backup();
      PassportBackup? remote;
      try {
        final snapshot = await doc.get();
        final data = snapshot.data();
        if (data != null) remote = PassportBackup.fromMap(data);
      } catch (_) {
        // Offline with nothing cached: back up this phone's copy.
      }
      final merged = remote == null ? local : local.mergedWith(remote);
      if (remote != null) {
        await store.restore(merged);
        _ref
          ..invalidate(passportCheckInsProvider)
          ..invalidate(passportSpotChoicesProvider)
          ..invalidate(passportIdentityProvider);
      }
      // Not awaited: offline, the write waits in Firestore's queue.
      final fields = {
        ...merged.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      unawaited(doc.set(fields).catchError((Object _) {}));
    } catch (_) {
      // The backup is a safety net; the passport works without it.
    }
  }
}

final passportBackupServiceProvider = Provider<PassportBackupService>(
  PassportBackupService.new,
);
