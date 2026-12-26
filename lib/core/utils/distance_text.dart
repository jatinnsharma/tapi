/// "180 m", "3.4 km", "27 km": only as exact as anyone needs.
String distanceText(double km) {
  final tens = (km * 100).round();
  if (tens < 100) return '${tens < 1 ? 10 : tens * 10} m';
  if (km < 10) return '${km.toStringAsFixed(1)} km';
  return '${km.round()} km';
}

/// Closer than this, you're there.
const hereKm = 0.1;
