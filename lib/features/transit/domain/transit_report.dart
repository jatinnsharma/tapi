import 'package:intl/intl.dart';

import '../../planner/domain/trip_leg.dart';

/// What a traveller saw at the bus stand.
enum TransitReportStatus {
  ran('Ran on time'),
  late('Ran late'),
  changed('Different time'),
  cancelled("Didn't run");

  const TransitReportStatus(this.label);
  final String label;

  static TransitReportStatus? parse(String? raw) {
    for (final s in TransitReportStatus.values) {
      if (s.name == raw) return s;
    }
    return null;
  }
}

/// One traveller's report on one bus, on one day, from one stop: "the 9:30
/// from Reckong Peo ran", "it left at 10:05", "it didn't run".
class TransitReport {
  const TransitReport({
    required this.serviceId,
    required this.stopId,
    required this.date,
    required this.scheduled,
    required this.status,
    required this.uid,
    this.actual,
  });

  final String serviceId;
  final String stopId;

  /// The day, as "2026-12-14".
  final String date;

  /// The listed departure, "09:30".
  final String scheduled;
  final TransitReportStatus status;

  /// The time it actually left, "10:05", for [TransitReportStatus.late] and
  /// [TransitReportStatus.changed].
  final String? actual;
  final String uid;

  /// One report per traveller per bus per day: a second one replaces it.
  String get docId => '${serviceId}_${stopId}_${scheduled.replaceAll(':', '')}_${date}_$uid';

  Map<String, dynamic> toMap() => {
    'serviceId': serviceId,
    'stopId': stopId,
    'date': date,
    'scheduled': scheduled,
    'status': status.name,
    'actual': actual,
    'uid': uid,
  };

  static TransitReport? fromMap(Map<String, dynamic> map) {
    final status = TransitReportStatus.parse(map['status'] as String?);
    final serviceId = map['serviceId'] as String?;
    final stopId = map['stopId'] as String?;
    final date = map['date'] as String?;
    final scheduled = map['scheduled'] as String?;
    final uid = map['uid'] as String?;
    if (status == null ||
        serviceId == null ||
        stopId == null ||
        date == null ||
        scheduled == null ||
        uid == null) {
      return null;
    }
    return TransitReport(
      serviceId: serviceId,
      stopId: stopId,
      date: date,
      scheduled: scheduled,
      status: status,
      uid: uid,
      actual: map['actual'] as String?,
    );
  }
}

String reportDate(DateTime day) => DateFormat('yyyy-MM-dd').format(day);

/// What travellers have said about a bus lately, for one line under it:
/// "Ran today (2 travellers)", "Didn't run on 12 Dec", "Left at 10:05 on 13
/// Dec". The newest day wins; on that day the most common report does.
/// Null with no reports.
String? summarizeReports(List<TransitReport> reports, {required DateTime today}) {
  if (reports.isEmpty) return null;
  final newestDate = reports
      .map((r) => r.date)
      .reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
  final thatDay = [for (final r in reports) if (r.date == newestDate) r];
  final counts = <TransitReportStatus, int>{};
  for (final r in thatDay) {
    counts[r.status] = (counts[r.status] ?? 0) + 1;
  }
  final top = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
  final when = newestDate == reportDate(today)
      ? 'today'
      : newestDate == reportDate(today.subtract(const Duration(days: 1)))
      ? 'yesterday'
      : 'on ${DateFormat('EEE d MMM').format(DateTime.parse(newestDate))}';
  final who = top.value == 1 ? '1 traveller' : '${top.value} travellers';
  final actual = thatDay
      .firstWhere((r) => r.status == top.key, orElse: () => thatDay.first)
      .actual;
  final at = parseClock(actual);
  return switch (top.key) {
    TransitReportStatus.ran => 'Ran $when ($who)',
    TransitReportStatus.cancelled => "Didn't run $when ($who)",
    TransitReportStatus.late || TransitReportStatus.changed =>
      at == null
          ? '${top.key.label} $when ($who)'
          : 'Left at ${formatClock(at)} $when ($who)',
  };
}
