import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/firebase_status.dart';
import '../domain/transit_report.dart';

final transitReportsRepositoryProvider =
    Provider<TransitReportsRepository?>((ref) {
      // No Firebase (no google-services.json): reports are off.
      if (!ref.watch(firebaseReadyProvider)) return null;
      return TransitReportsRepository(FirebaseFirestore.instance);
    });

/// Reports on one bus ("serviceId|stopId|HH:mm") from the last two weeks.
/// Empty without Firebase or when they can't be read.
final transitReportsProvider = FutureProvider.autoDispose
    .family<List<TransitReport>, String>((ref, key) async {
      final repo = ref.watch(transitReportsRepositoryProvider);
      if (repo == null) return const [];
      final parts = key.split('|');
      try {
        return await repo.recent(parts[0], parts[1], parts[2]);
      } catch (_) {
        return const [];
      }
    });

/// Travellers' reports on whether buses ran, so timings stay honest
/// between timetable updates. Stored in `transit_reports`, one document per
/// traveller per bus per day ([TransitReport.docId]).
class TransitReportsRepository {
  TransitReportsRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _reports =>
      _firestore.collection('transit_reports');

  Future<void> submit(TransitReport report) {
    return _reports.doc(report.docId).set({
      ...report.toMap(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Reports on [serviceId] leaving [stopId] at [scheduled] in the last
  /// [days] days, newest first.
  Future<List<TransitReport>> recent(
    String serviceId,
    String stopId,
    String scheduled, {
    int days = 14,
  }) async {
    final since = reportDate(DateTime.now().subtract(Duration(days: days)));
    final snapshot = await _reports
        .where('serviceId', isEqualTo: serviceId)
        .where('stopId', isEqualTo: stopId)
        .where('scheduled', isEqualTo: scheduled)
        .where('date', isGreaterThanOrEqualTo: since)
        .orderBy('date', descending: true)
        .limit(50)
        .get();
    return [
      for (final doc in snapshot.docs) ?TransitReport.fromMap(doc.data()),
    ];
  }

  /// Removes everything [uid] reported (account deletion).
  Future<void> deleteAllFor(String uid) async {
    final mine = await _reports.where('uid', isEqualTo: uid).get();
    for (final doc in mine.docs) {
      await doc.reference.delete();
    }
  }
}
