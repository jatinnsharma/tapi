import 'dart:math' as math;

/// Sunrise and sunset for a day and place, worked out on the phone (NOAA's
/// approximation, within a minute or two), so it works offline. Times are
/// for a flat horizon: in a deep valley the sun clears the ridges later and
/// drops behind them earlier.
class SunTimes {
  const SunTimes(this.sunrise, this.sunset);

  final DateTime sunrise;
  final DateTime sunset;

  /// The soft light for photos and video: the first and last hour of sun.
  DateTime get morningGoldenEnd => sunrise.add(const Duration(hours: 1));
  DateTime get eveningGoldenStart => sunset.subtract(const Duration(hours: 1));

  Duration get daylight => sunset.difference(sunrise);
}

/// [SunTimes] on [date] at [latitude], [longitude], as local clock times
/// [utcOffset] ahead of UTC (India's +5:30 by default). Null where the sun
/// doesn't rise or set that day (far north or south).
SunTimes? sunTimesFor(
  DateTime date,
  double latitude,
  double longitude, {
  Duration utcOffset = const Duration(hours: 5, minutes: 30),
}) {
  final day = DateTime(date.year, date.month, date.day);
  final dayOfYear = day.difference(DateTime(date.year)).inDays + 1;
  final leap =
      date.year % 4 == 0 && (date.year % 100 != 0 || date.year % 400 == 0);
  final g = 2 * math.pi / (leap ? 366 : 365) * (dayOfYear - 1);

  // Equation of time (minutes) and the sun's declination (radians).
  final eqTime = 229.18 *
      (0.000075 +
          0.001868 * math.cos(g) -
          0.032077 * math.sin(g) -
          0.014615 * math.cos(2 * g) -
          0.040849 * math.sin(2 * g));
  final decl = 0.006918 -
      0.399912 * math.cos(g) +
      0.070257 * math.sin(g) -
      0.006758 * math.cos(2 * g) +
      0.000907 * math.sin(2 * g) -
      0.002697 * math.cos(3 * g) +
      0.00148 * math.sin(3 * g);

  final lat = latitude * math.pi / 180;
  // 90.833°: the sun's radius and refraction at the horizon.
  final cosHa = math.cos(90.833 * math.pi / 180) /
          (math.cos(lat) * math.cos(decl)) -
      math.tan(lat) * math.tan(decl);
  if (cosHa < -1 || cosHa > 1) return null;
  final ha = math.acos(cosHa) * 180 / math.pi;

  final offset = utcOffset.inMinutes;
  final riseMinutes = 720 - 4 * (longitude + ha) - eqTime + offset;
  final setMinutes = 720 - 4 * (longitude - ha) - eqTime + offset;
  DateTime at(double minutes) =>
      day.add(Duration(seconds: (minutes * 60).round()));
  return SunTimes(at(riseMinutes), at(setMinutes));
}
