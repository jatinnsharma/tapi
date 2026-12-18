import '../../planner/domain/trip_leg.dart';

/// Luggage and cancelling rules for the kinds of ride on a trip, from the
/// operators' own rules. Only Indian Railways, HRTC and domestic flights
/// are covered; private buses and cabs set their own.
class RideRules {
  const RideRules(this.title, this.luggage, this.cancelling, this.source);

  /// "Trains", "HRTC buses", "Flights".
  final String title;
  final String? luggage;
  final String? cancelling;
  final String source;
}

/// Checked against the sources on this date.
const rideRulesCheckedOn = '2026-12-18';

const trainRules = RideRules(
  'Trains',
  'Free luggage per person: 70 kg in AC First, 50 kg in AC 2-tier, 40 kg in '
      'AC 3-tier, chair car and sleeper, 35 kg in second class; children 5–11 '
      'get half. More is charged, and AC 3-tier and chair car allow no more '
      'than 40 kg.',
  'Confirmed tickets, since 1 April 2026: cancel 72 hours or more before and '
      'only a flat ₹60–240 per person is kept (plus GST on AC); 24–72 hours before, 25% of the '
      'fare; 8–24 hours, 50%; under 8 hours, no refund.',
  'indianrail.gov.in (luggage rules); businesstoday.in (refund rules from '
      '1 Apr 2026)',
);

const hrtcRules = RideRules(
  'HRTC buses',
  'Two pieces or 30 kg of your own luggage go free with each passenger.',
  'Online tickets: 10% is kept if you cancel more than 12 hours before the '
      'bus leaves its first stop, 25% between 12 and 4 hours; in the last '
      '4 hours you can’t cancel. Cancel from your HRTC account, not at the '
      'counter.',
  'online.hrtchp.com (terms); tribuneindia.com (HRTC luggage)',
);

const flightRules = RideRules(
  'Flights',
  'Most domestic economy fares: one cabin bag up to 7 kg and one check-in bag '
      'up to 15 kg. IndiGo’s cheapest “Lite” fare has no check-in bag.',
  null,
  'goindigo.in (baggage allowance, Lite fare); outlookbusiness.com (airline '
      'baggage rules)',
);

/// The rules for the rides in [legs], once per kind, in the order they come.
List<RideRules> rideRulesFor(Iterable<TripLeg> legs) {
  final out = <RideRules>[];
  for (final leg in legs) {
    final rules = switch (leg.mode) {
      TripLegMode.train => trainRules,
      TripLegMode.flight => flightRules,
      TripLegMode.bus when leg.operator == 'HRTC' => hrtcRules,
      _ => null,
    };
    if (rules != null && !out.contains(rules)) out.add(rules);
  }
  return out;
}
