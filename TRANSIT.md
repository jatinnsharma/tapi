# Bus timetables (HRTC and local transport)

Tabi plans trips around real buses where it has a timetable: how to get there,
which bus to catch between towns, and the last bus back. It starts with
Kinnaur (Chandigarh / Shimla → Reckong Peo → Kalpa, Sangla, Chitkul, Nako,
Kaza).

## What the user sees

- **Essentials → Getting there.** Every bus from where they start to the
  destination and back: departure, arrival (with "+1" for overnight), the
  exact boarding point (e.g. "ISBT Sector 43 (HRTC counters)" vs "Opposite
  ISBT Sector 43" for private AC buses), fare in ₹, and a "Suggested" badge.
  If the trip has no starting city, the card asks for one.
- **Plan → Getting around by bus.** Per day: the buses for each move between
  towns, the last way back to where they sleep, and a warning when a day
  can't work by bus (e.g. Chitkul as a day trip from Kalpa: the bus gets in at
  2 PM, after the last one back).
- **Plan → timeline.** A stop reached by bus shows the bus ("Bus 9:30 AM →
  12:00 PM · HRTC Ordinary · 2h 30m") instead of a road estimate.
- **Ecosystem → Transport.** A from/to timetable search that works offline.
- **Booking.** An HRTC link for Himachal trips.

## How it works

| Piece | File |
| --- | --- |
| Timetable data | `assets/data/transit_india.json` |
| Models (stop, service, trip, journey) | `lib/features/transit/domain/transit.dart` |
| Search (direct, up to 2 changes, last bus, suggestion) | `lib/features/transit/domain/transit_index.dart` |
| Loading + Riverpod providers | `lib/features/transit/data/transit_repository.dart` |
| Per-day advice, trip base, suggested legs | `lib/features/transit/domain/day_transit_advice.dart` |
| Structured leg on trips | `lib/features/planner/domain/trip_leg.dart` (`TripStop.legFromPrevious`, `TripPlan.gettingThere` / `returnJourney`) |
| Planner: prompt grounding, leg checks | `lib/features/planner/data/trip_planner_service.dart` (`transitFor`, `transitPromptSection`, `verifyLegs`) |
| UI | `getting_there_card.dart`, `itinerary_detail_screen.dart`, `ecosystem/presentation/transport_screen.dart` |

- **Planner.** Gets the timetable's buses near the destination and the
  suggested journey, and adds them to the Gemini prompt with rules: Day 1
  starts on arrival, moves between towns only on listed buses, never invent
  times. Each bus leg the AI returns is checked: one in the timetable is
  replaced by the timetable's ride (boarding point, fare); one that isn't is
  marked "check time locally". Bus legs are only asked for where a
  timetable exists.
- **Suggested journey.** An overnight bus that arrives by noon wins (comfier
  class first: Himmani / deluxe / AC); otherwise the shortest door to door.
  For Chandigarh → Kalpa that's the 5:50 PM Himmani, then the morning shuttle
  up from Peo.
- **Legs follow their stop.** Each leg records the stop it leaves from, so a
  reorder hides a leg that no longer applies instead of showing the wrong bus.
- **Saved with the trip.** `gettingThere` / `returnJourney` are stored on the
  plan, so they show offline and for friends the trip is shared with.
  Older trips without these fields load as before.

## Adding or fixing a route

Each service lists the stops it calls at, with minutes since it left its first
stop, and either fixed departures or a frequency:

```json
{
  "id": "hrtc-peo-chitkul-0930",
  "operator": "HRTC",
  "serviceClass": "Ordinary",
  "mode": "bus",
  "calls": [
    {"stop": "reckong-peo", "at": 0},
    {"stop": "sangla", "at": 150},
    {"stop": "chitkul", "at": 270}
  ],
  "departures": ["09:30"],
  "fareInr": null,
  "boardingPoint": "Reckong Peo bus stand",
  "notes": "...",
  "source": "where the timing came from",
  "approximate": true
}
```

- One service covers every stop on the way, so Peo → Sangla and Sangla →
  Chitkul both come from the bus above.
- Shuttles (shared jeeps, mini buses) use
  `"frequency": {"everyMinutes": 20, "first": "07:00", "last": "18:00"}`.
- `fareInr` is for the whole route; part of a route shows no fare.
- A service that names an unknown stop is skipped when loading (the tests
  check that none is).
- Add stop names people use to `aliases` ("recong peo", "isbt 43").
- Set `approximate` unless the time comes from HRTC or a booking listing,
  and update `checkedOn` at the top.

## Data caveats

Timings come from HRTC booking partners (redBus, AbhiBus, Goibibo) and
traveller guides, checked 2026-12-08. They change with the season, and winter
snow can cancel buses; the app says so wherever it shows times. HRTC is
trialling a live bus tracking system (RTPIS); when it has a public feed, it can
replace or refresh this file.

## Next steps

- Let travellers confirm a bus ("did the 9:30 run today?") for XP, to keep
  timings fresh.
- More regions: Manali / Lahaul, Dharamshala, Spiti from Manali.
- A "Start day" flow that alerts before the bus leaves.
