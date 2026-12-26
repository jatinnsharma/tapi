import 'package:intl/intl.dart';

import '../../notifications/domain/trip_alerts.dart';
import '../../planner/domain/trip_leg.dart';
import '../../planner/domain/trip_plan.dart';
import '../../weather/domain/weather_model.dart';

/// Open-Meteo (WMO) codes for weather that delays or stops buses on
/// mountain roads: moderate or heavy snow, snow showers, freezing rain,
/// heavy rain and thunderstorms.
const roadRiskCodes = {56, 57, 65, 66, 67, 73, 75, 77, 82, 85, 86, 95, 96, 99};

/// A day when the trip has a bus and the forecast is bad for the roads.
class TravelWeatherWarning {
  const TravelWeatherWarning({
    required this.date,
    required this.legs,
    required this.forecast,
  });

  final DateTime date;
  final List<TripLeg> legs;
  final DailyForecast forecast;

  bool get snow => isSnowCode(forecast.weatherCode);

  /// "Snow on Sun 27 Dec: Chandigarh → Reckong Peo".
  String get message {
    final day = DateFormat('EEE d MMM').format(date);
    final buses = legs
        .map((l) => [?l.from, ?l.to].join(' → '))
        .where((r) => r.isNotEmpty)
        .toSet()
        .join(', ');
    final what = snow ? 'Snow' : forecast.conditionDescription;
    return '$what on $day${buses.isEmpty ? '' : ': $buses'}';
  }

  /// What to do about it, the same for every day.
  static const advice =
      'Mountain buses run late or are cancelled in this weather. Ask at the '
      'bus stand the day before, and keep a spare day if you can.';
}

/// The days [plan] takes a timed bus (the journey there, legs within days,
/// the journey back), with their legs.
Map<DateTime, List<TripLeg>> busDaysOf(TripPlan plan) {
  final start = plan.startDate;
  if (start == null) return const {};
  final day1 = DateTime(start.year, start.month, start.day);
  final out = <DateTime, List<TripLeg>>{};
  void add(DateTime at, TripLeg leg) =>
      out.putIfAbsent(DateTime(at.year, at.month, at.day), () => []).add(leg);

  for (final t in scheduleLegs(
    plan.gettingThere,
    departureDayFor(plan.gettingThere, day1),
  )) {
    add(t.departs, t.leg);
  }
  for (final day in plan.days) {
    for (var i = 0; i < day.stops.length; i++) {
      final leg = day.legInto(i);
      if (leg != null && leg.mode.isScheduled) {
        add(DateTime(day1.year, day1.month, day1.day + day.dayNumber - 1), leg);
      }
    }
  }
  for (final t in scheduleLegs(
    plan.returnJourney,
    DateTime(day1.year, day1.month, day1.day + plan.daysCount - 1),
  )) {
    add(t.departs, t.leg);
  }
  return out;
}

/// Bus days of [plan] where [forecast] has weather in [roadRiskCodes].
List<TravelWeatherWarning> travelWeatherWarnings(
  TripPlan plan,
  List<DailyForecast> forecast,
) {
  final byDate = {
    for (final f in forecast)
      DateTime(f.date.year, f.date.month, f.date.day): f,
  };
  final warnings = [
    for (final entry in busDaysOf(plan).entries)
      if (byDate[entry.key] case final f?
          when roadRiskCodes.contains(f.weatherCode))
        TravelWeatherWarning(date: entry.key, legs: entry.value, forecast: f),
  ];
  warnings.sort((a, b) => a.date.compareTo(b.date));
  return warnings;
}
