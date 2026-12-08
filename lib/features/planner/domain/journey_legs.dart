import '../../transit/domain/route_modes.dart';
import 'trip_leg.dart';

/// A journey picked on Getting there, as the trip's own legs (saved in
/// `gettingThere`, so it shows offline and for friends the trip is shared
/// with).
List<TripLeg> tripLegsFor(JourneyOption option) => [
  for (final leg in option.legs)
    TripLeg(
      mode: switch (leg.mode) {
        TransportMode.bus => TripLegMode.bus,
        TransportMode.train => TripLegMode.train,
        TransportMode.flight => TripLegMode.flight,
        TransportMode.taxi => TripLegMode.cab,
        TransportMode.jeep => TripLegMode.sharedJeep,
      },
      from: leg.from,
      to: leg.to,
      departs: leg.departs,
      durationMinutes: leg.minutes,
      operator: leg.operator,
      serviceName: leg.name,
      fareInr: leg.fareInr,
      approximate: leg.approximate,
    ),
];

/// Whether the saved [legs] are [option] (same modes, places and times).
bool isSavedJourney(JourneyOption option, List<TripLeg> legs) {
  if (legs.length != option.legs.length) return false;
  for (var i = 0; i < legs.length; i++) {
    final a = option.legs[i];
    final b = legs[i];
    if (a.from != b.from || a.to != b.to || a.departs != b.departs) {
      return false;
    }
  }
  return true;
}
