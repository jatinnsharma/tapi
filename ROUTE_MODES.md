# Transport modes: only what exists for a route

Getting there shows only the ways a user can actually travel: a train or
flight chip appears only if one runs, and a train or flight that reaches only
a nearby hub becomes one combined journey ("Flight to Chandigarh airport,
then bus").

## What the user sees (`TravelModesCard`)

- **Mode chips** (Bus / Train / Flight / Taxi) only for modes that exist on
  the day; a missing mode is hidden, not greyed out. "All" shows everything.
- **One collapsed line on why**: "No trains or flights go to Kalpa; the
  nearest are Shimla station, 245 km, and Chandigarh airport, 345 km." The
  nearest hub is named only when it is beyond `maxHubRoadKm`. "No buses" is
  said only when the bus timetable covers both places (`BusLookup.covers`),
  so Delhi → Varanasi never claims there are no buses. Tap to expand.
- **Suggested journey** on top (badge), chosen across all modes: fewest
  minutes, plus 45 minutes per change and half the taxi time (cost and
  fatigue). A public option beats taxi-only when one exists. On a budget or
  moderate trip a flight is suggested only when nothing on the ground runs,
  and an overnight bus or train (leaves 4 PM or later, gets in 4 AM–noon
  the next day: `JourneyOption.overnight`) wins over a day journey.
- **Labels per person**: Cheapest, Fastest and Best value pills
  (`journeyLabels`). Fastest counts waits; Cheapest and Best value only
  among journeys with every fare listed (never guessed); Best value adds a
  hotel night (the budget estimate's stay rate, two to a room) to a journey
  that isn't overnight. A taxi fare is shared, one car per four.
- **Overnight saving**: "Overnight: saves a hotel night (about ₹400–900
  per person) and a day", from `TripBudget.hotelNightPerPersonInr`.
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

A hub more than `maxHubRoadKm` (200 km) by road from the destination is not
used: Kalpa, Chitkul and Kaza show no train or flight, Manali no train
(Chandigarh is 310 km), Varanasi both. `reachableModes(catalog, place)`
gives the same answer without a starting city (booking links). Routes
with `validFrom` / `validUntil` only run on those dates; a hub road with
`months` is only open then (Manali–Kaza June–October).

Results serialise (`TravelModes.toJson` / `fromJson`) so they can be saved on
the trip next to `gettingThere` / `returnJourney` and shown offline.

## Wired into the app

- **Everywhere else** a mode is named, only real ones: the booking links
  (`bookingLinksFor(plan, modes:)`: no "Trains" or "Flights" link where none
  runs), the budget line ("Train + cab there & back", naming only legs
  whose fare is in the total),
  the packing list ("Tickets for the journey"), the season note and the
  planner prompt ("There are no trains or flights on this route.").
- **Budget picks the class**: trains `trainClassFor` (Budget SL, Moderate
  3A / CC, Luxury 2A where the train has it); buses: a budget trip gets the
  cheaper overnight bus (`TransitIndex.recommended(budget:)`, ordinary over
  Himmani or Volvo), others the comfier one.
- **Getting there** (`getting_there_card.dart`): once the trip has a
  starting city, `TravelModesSection` sits at the top: chips, why line,
  Suggested journey and the other ways. Tapping a journey saves it as the
  trip's `gettingThere` legs (bus, train, flight, cab, shared jeep), so it
  shows offline and for friends; "Your journey" marks it. The detailed bus
  list follows under "All buses".
- **Buses** come from the bundled timetable through `TimetableBusLookup`
  (`transit/domain/timetable_bus_lookup.dart`): the timetable's recommended
  journey between two places (overnight Himmani first), for the travel
  month. Route-table places map to timetable stops by id, else by name
  (`chandigarh` → Chandigarh ISBT Sector 43).
- **Planner** (`trip_planner_service.dart`): `transitFor(..., routes:)`
  adds `TripTransit.modes`; `transitPromptSection` appends "GETTING THERE
  (every way that exists)" with `modesPromptSection`, even where there is no
  bus timetable, so the AI only suggests trains and flights that run.
- Private bus operators book through `booking.bus` (redBus); HRTC through
  its own site.

## Data

`route_modes.json` is a static route table (no live train or flight data
yet), checked 2026-12-08 (Varanasi airport and the Delhi–Varanasi flight
2026-12-10):

- 12011 Kalka Shatabdi: New Delhi 07:40 → Kalka 11:40 (Chandigarh 11:07).
- 12045 Shatabdi: New Delhi 19:15 → Chandigarh 22:35.
- 52451 Shivalik Deluxe (toy train): Kalka 05:45 → Shimla 10:40.
- Delhi–Kullu direct flights ended after 24 Oct 2026; until 27 Mar 2027
  Kullu is linked only to Jaipur and Dehradun (a few days a week).
- Delhi–Chandigarh, Delhi–Kangra and Delhi–Varanasi flights: approximate,
  check before relying on them. Road km and minutes are approximate.
- Delhi buses are in the bus timetable (`transit_india.json`): HRTC Volvo
  Delhi ISBT Kashmere Gate → Manali (overnight, approximate) and Delhi ⇄
  Chandigarh about every half hour.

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
- `maxHubRoadKm` is 200 km (was 400): Delhi → Kalpa now goes by bus via
  Chandigarh, not "fly to Chandigarh, then 345 km".
