import 'package:latlong2/latlong.dart';

import 'ways_there.dart' show inHills;

/// How long a drive takes in real life. The routing server takes hill roads
/// at the speed of the plains (258 km of the Spiti road in three hours); up
/// there nobody averages more than about 28 km/h, nor more than 60 km/h on a
/// long road below. What the server says stands when it is slower.
Duration realDriveTime({
  required double meters,
  required Duration routed,
  required LatLng from,
  required LatLng to,
}) {
  const parts = 20;
  var inHillsCount = 0;
  for (var i = 0; i <= parts; i++) {
    final t = i / parts;
    final at = LatLng(
      from.latitude + (to.latitude - from.latitude) * t,
      from.longitude + (to.longitude - from.longitude) * t,
    );
    if (inHills(at)) inHillsCount++;
  }
  // For the same straight line a hill road is longer: 1.7 times it, against
  // 1.3 in the plains.
  final hilly = inHillsCount * 1.7;
  final share = hilly / (hilly + (parts + 1 - inHillsCount) * 1.3);
  final km = meters / 1000;
  final hours = km * share / 28 + km * (1 - share) / 60;
  final least = Duration(seconds: (hours * 3600).round());
  return routed > least ? routed : least;
}

/// A drive's length as people say it: to ten minutes, and past three hours
/// to the half hour. Nobody knows it better before setting off.
int roundedDriveMinutes(Duration time) {
  final step = time.inMinutes >= 180 ? 30 : 10;
  final rounded = (time.inMinutes / step).round() * step;
  return rounded < 10 ? 10 : rounded;
}
