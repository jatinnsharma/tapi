import 'passport_event.dart';
import 'passport_region.dart';
import 'passport_spot.dart';
import 'passport_stamp.dart';

/// Places stamped (cities) that earn a passport milestone badge.
const passportMilestones = [5, 10, 25];

/// The milestones reached with [cities] cities stamped.
List<int> reachedMilestones(int cities) => [
  for (final milestone in passportMilestones)
    if (cities >= milestone) milestone,
];

/// The next milestone after [cities], or null once all are reached.
int? nextMilestone(int cities) {
  for (final milestone in passportMilestones) {
    if (cities < milestone) return milestone;
  }
  return null;
}

enum StampEventKind { city, spot, event, visa, region, milestone }

/// Something new in the passport, worth a stamp moment.
class StampEvent {
  const StampEvent._(
    this.kind,
    this.key, {
    this.stamp,
    this.spotStamp,
    this.eventStamp,
    this.region,
    this.milestone,
  });

  final StampEventKind kind;

  /// Stable id, remembered once shown so it is never shown twice.
  final String key;

  /// The city stamp (for city, spot and visa events).
  final PassportStamp? stamp;
  final SpotStamp? spotStamp;
  final EventStamp? eventStamp;

  /// A state whose every city is now stamped.
  final RegionProgress? region;
  final int? milestone;

  PassportSpot? get spot => spotStamp?.spot;
}

String _cityKey(PassportStamp stamp) => 'city:${stamp.city.id}';
String _spotKey(SpotStamp spot) => 'spot:${spot.spot.id}';
String _eventKey(EventStamp event) => 'event:${event.event.id}';
String _visaKey(PassportStamp stamp) =>
    'visa:${stamp.city.id}:${stamp.visaType.name}';
String _milestoneKey(int milestone) => 'milestone:$milestone';
String _regionKey(RegionProgress region) => 'region:${region.state}';

/// Every key the passport has right now: what [newStampEvents] would show
/// if none had been seen.
Set<String> allStampKeys(
  List<PassportStamp> stamps, {
  List<RegionProgress> regions = const [],
}) => {
  for (final stamp in stamps) ...[
    _cityKey(stamp),
    for (final spot in stamp.spotStamps) _spotKey(spot),
    for (final event in stamp.eventStamps) _eventKey(event),
    if (stamp.visaType != VisaType.tourist) _visaKey(stamp),
  ],
  for (final region in regions)
    if (region.complete) _regionKey(region),
  for (final milestone in reachedMilestones(stamps.length))
    _milestoneKey(milestone),
};

/// What is new since [seen]: city stamps first earned, spot seals, event
/// stamps, visa upgrades (Resident, Explorer) per city, then completed
/// regions and milestones. A new city's own visa upgrade is folded into its
/// city event.
List<StampEvent> newStampEvents(
  List<PassportStamp> stamps,
  Set<String> seen, {
  List<RegionProgress> regions = const [],
}) {
  final events = <StampEvent>[];
  for (final stamp in stamps) {
    final newCity = !seen.contains(_cityKey(stamp));
    if (newCity) {
      events.add(
        StampEvent._(StampEventKind.city, _cityKey(stamp), stamp: stamp),
      );
    }
    for (final spot in stamp.spotStamps) {
      if (!seen.contains(_spotKey(spot))) {
        events.add(
          StampEvent._(
            StampEventKind.spot,
            _spotKey(spot),
            stamp: stamp,
            spotStamp: spot,
          ),
        );
      }
    }
    for (final event in stamp.eventStamps) {
      if (!seen.contains(_eventKey(event))) {
        events.add(
          StampEvent._(
            StampEventKind.event,
            _eventKey(event),
            stamp: stamp,
            eventStamp: event,
          ),
        );
      }
    }
    if (!newCity &&
        stamp.visaType != VisaType.tourist &&
        !seen.contains(_visaKey(stamp))) {
      events.add(
        StampEvent._(StampEventKind.visa, _visaKey(stamp), stamp: stamp),
      );
    }
  }
  for (final region in regions) {
    if (region.complete && !seen.contains(_regionKey(region))) {
      events.add(
        StampEvent._(
          StampEventKind.region,
          _regionKey(region),
          region: region,
        ),
      );
    }
  }
  for (final milestone in reachedMilestones(stamps.length)) {
    if (!seen.contains(_milestoneKey(milestone))) {
      events.add(
        StampEvent._(
          StampEventKind.milestone,
          _milestoneKey(milestone),
          milestone: milestone,
        ),
      );
    }
  }
  return events;
}
