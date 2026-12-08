# Transport modes: only what exists for a route

Getting there shows only the ways a user can actually travel: a train or
flight chip appears only if one runs, and a train or flight that reaches only
a nearby hub becomes one combined journey ("Flight to Chandigarh airport,
then bus").

## What the user sees (`TravelModesCard`)

- **Mode chips** (Bus / Train / Flight / Taxi) only for modes that exist on
  the day; a missing mode is hidden, not greyed out. "All" shows everything.
- **One collapsed line on why**: "No flights go to Manali; trains go as far
  as Chandigarh station." Tap to expand.
- **Suggested journey** on top (badge), chosen across all modes: fewest
  minutes, plus 45 minutes per change and half the taxi time (cost and
  fatigue). A public option beats taxi-only when one exists.
- **Other ways**, sortable: Fastest / Cheapest / Most comfortable (comfort
  is the worst leg: flight 4, train and taxi 3, bus 2, shared jeep 1).
- **Each journey card**: total time, total fare (or a taxi range, "+ other
  legs" when some legs have no fare), changes, then each leg with its
  service, departure time, duration and road km for taxis.
- **Booking per leg**: IRCTC for trains, HRTC for Himachal buses, a flight
  search for flights. Shared jeeps and shuttles say "Pay on board"; taxis
  "Arrange locally".
- **Warnings**: "Snow often cancels this in winter" (Dec–Mar, on legs into
  snowy places and the Kalka–Shimla toy train) and "Check time locally" on
  approximate timings.
- **Nothing public?** "No public transport serves this route. A taxi or your
  own car is the way in." with the taxi estimate and a local tip (Kaza in
  winter).

## How it works

| Piece | File |
| --- | --- |
| Hubs, places (nearest railheads / airports), trains and flights | `assets/data/route_modes.json` |
| Models, `availableModes`, suggestion, sorting, prompt section | `lib/features/transit/domain/route_modes.dart` |
| Loading, `busLookupProvider`, `travelModesProvider` | `lib/features/transit/data/route_modes_repository.dart` |
| UI: `TravelModesSection` / `TravelModesCard` | `lib/features/transit/presentation/travel_modes_card.dart` |
| Tests | `test/route_modes_test.dart` |

`availableModes(catalog, from, to, buses:, day:)`:

1. A direct bus from the bus timetable.
2. Trains and flights from the origin's hubs, up to two in a row (Delhi →
   Kalka → Shimla), ending at one of the destination's hubs, then a bus from
   the hub's town if the timetable has one, else a taxi leg.
3. A taxi / self-drive all the way (straight line × 1.3, × 1.6 in the hills;
   32 km/h in the hills, 50 on the plains; ₹30–45 a km, at least ₹250).

A hub more than `maxHubRoadKm` (400 km) by road from the destination is not
used. Routes with `validFrom` / `validUntil` only run on those dates; a hub
road with `months` is only open then (Manali–Kaza June–October).

Results serialise (`TravelModes.toJson` / `fromJson`) so they can be saved on
the trip next to `gettingThere` / `returnJourney` and shown offline.

## Wiring it into the transit code (not on GitHub yet)

The transit feature (`transit_index.dart`, `getting_there_card.dart`,
`trip_planner_service.dart` with `transitPromptSection`) is only on the local
machine, so these three steps are left:

1. **Bus timetable.** Implement `BusLookup` over the timetable and override
   the provider, so direct and hub → destination buses come from it:

   ```dart
   class TimetableBusLookup implements BusLookup {
     TimetableBusLookup(this.index);
     final TransitIndex index;

     @override
     BusRide? bestBus(String fromPlaceId, String toPlaceId) {
       final journey = index.suggestedJourney(fromPlaceId, toPlaceId);
       if (journey == null) return null;
       return BusRide(
         minutes: journey.duration.inMinutes,
         operator: journey.operator,          // "HRTC" → HRTC booking
         name: journey.label,
         departs: journey.departsLabel,
         fareInr: journey.fareInr,
         approximate: journey.approximate,
         bookable: !journey.isShuttle,        // shuttles: "Pay on board"
       );
     }
   }

   // in ProviderScope overrides, or by making busLookupProvider read it:
   busLookupProvider.overrideWith(
     (ref) => TimetableBusLookup(ref.watch(transitIndexProvider)),
   ),
   ```

   Place ids here are the route table's (`kalpa`, `reckong-peo`,
   `chandigarh`, `shimla`, `kalka`…); map them to timetable stop ids if they
   differ.
2. **Getting there.** Put `TravelModesSection(from: trip.startingFrom, to:
   trip.destination, day: trip.startDate)` at the top of
   `getting_there_card.dart`; save `TravelModes.toJson()` on the plan for
   offline.
3. **Planner prompt.** Add `modesPromptSection(modes)` to
   `transitPromptSection` so the AI only suggests trains and flights that run.

## Data

`route_modes.json` is a static route table (no live train or flight data
yet), checked 2026-12-08:

- 12011 Kalka Shatabdi: New Delhi 07:40 → Kalka 11:40 (Chandigarh 11:07).
- 12045 Shatabdi: New Delhi 19:15 → Chandigarh 22:35.
- 52451 Shivalik Deluxe (toy train): Kalka 05:45 → Shimla 10:40.
- Delhi–Kullu direct flights ended after 24 Oct 2026; until 27 Mar 2027
  Kullu is linked only to Jaipur and Dehradun (a few days a week).
- Delhi–Chandigarh and Delhi–Kangra flights: approximate, check before
  relying on them. Road km and minutes are approximate.

### Adding a route

```json
{"id": "12011-ndls-klk", "mode": "train", "from": "NDLS", "to": "KLK",
 "operator": "IRCTC", "name": "12011 Kalka Shatabdi", "departs": "07:40",
 "minutes": 240, "approximate": false}
```

`operator` picks the booking site from `booking`; `validFrom` /
`validUntil` (YYYY-MM-DD) for seasonal or ending flights; `winterSnow` for
legs snow cancels. A place lists `railheads` and `airports` with `roadKm`
and `roadMinutes` (and `months` if the road is seasonal).

## Open questions

- Live train and flight data later? (Static table for now.)
- Flight booking partner: a flight search link for now (`booking.flight`).
- `maxHubRoadKm` is 400 km; lower it if long hub journeys feel wrong.
