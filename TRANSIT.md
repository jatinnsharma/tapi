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
- **Ecosystem → Transport.** A from/to timetable search that works offline,
  with "Did it run?" reports from other travellers under each bus.
- **Booking.** An HRTC link for Himachal trips.
- **Budget.** The chosen buses' fares are in the estimate; legs with no
  listed fare (the shuttle up to Kalpa) are named as not included.
- **Bus alerts.** "Remind me before each bus" on Getting there: a
  notification 90 minutes before long-distance buses and 30 before local
  ones, timed from the trip dates (an overnight bus there leaves the day
  before day 1).
- **Where you sleep.** "Staying tonight" on each day; the bus advice plans
  the way back to it and the next day starts from it. The AI can set it too
  (`sleepAt`) when no bus gets back the same day.
- **Places to stay.** Hotels, guest houses and homestays from OpenStreetMap
  near each night's town, with a call button. No prices.
- **Taxi estimates.** Where no bus fits, the advice gives a rough fare from
  the road distance (₹30–45 a km, at least ₹250).
- **Weather on bus days.** Snow, heavy rain or storms forecast on a day with
  a bus shows a warning on Getting there.
- **Cash & signal.** ATMs and which networks work, per town (Peo has the
  ATMs; Kalpa and Chitkul have none; only BSNL in Chitkul).
- **Sunrise, sunset, golden hour.** On each dated day, worked out offline.
- **More regions.** Chandigarh ↔ Manali (Volvos and ordinary), Mandi,
  Chandigarh ↔ Dharamshala, and Manali ↔ Kaza (June to October only).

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

## Traveller reports

`transit_reports/{serviceId_stopId_HHmm_date_uid}` in Firestore: one per
traveller per bus per day (a second report replaces the first). The rules
check the id ends in the writer's uid, the fields and their formats, and
the server time. A composite index on serviceId, stopId, scheduled, date is
in `firestore.indexes.json`; deploy rules and indexes with
`firebase deploy --only firestore`. Account deletion removes a user's
reports. Reports give no XP: XP is server-verified, and a report can't be.

## Other data in the timetable file

- `calls[].km`: approximate road kilometres, for taxi estimates.
- `taxi`: the per-km range and minimum.
- `stops[].tips`: cash and network notes, with `tipsSource`.
- `services[].activeMonths`: months a seasonal bus runs (Manali–Kaza).

## CI

The workflow passes `GEMINI_API_KEY` and `MAPTILER_KEY` from the repo's
Actions secrets into the APK build; a missing secret leaves that feature off.

## Next steps

- Use traveller reports to flag a bus on the trip's own days ("reported
  cancelled yesterday").
- Live positions when HRTC publishes its tracking feed.

# Trip planner quality (Trello: trip planner cards)

## Verified places (`assets/data/places_himachal.json`)

Like the timetable, but for places: name, aliases, coordinates, altitude,
opening hours (OpenStreetMap format), entry fee, visit minutes, best months,
`indoor` (for Plan B), `priority` (1 = highlight, 3 = if there's time),
`permit`, `winterRisk`, source and `approximate`. Kinnaur first (Kalpa, Peo,
Sangla, Rakcham, Chitkul, Nako). The planner sends the places near the
destination to the AI with the rule "use only these", then matches every stop
(`groundDay`): a match takes the data's name, position, hours, fee and visit
time; a stop in a covered area with no match is labelled **AI suggestion**.
Stops show ✓ Verified, ≈ Approximate details, or AI suggestion.

## Feasibility (`day_feasibility.dart`)

Each day becomes a timeline from 9 AM (or after sunrise): travel by road
(× 1.3, or × 1.6 and slower in the hills, plus 10 minutes to find a cab; on
foot up to the traveller's walking limit), timed buses wait for their
departure, 15 minutes between stops. Checks: ends before dusk (sunset + 30
minutes, 7 PM without a date), every place open on arrival, the last bus back
(from the bus advice), no more than ~500 m higher a night above 3,000 m, and
winter risks on the places. New plans are fixed automatically: the best
order (all orders up to 6 stops), then the least important stops move to a
day with room, or are left out with a note. The day shows "This day may not
work" with a **Fix this day** button; arrival times show on each stop.

## Personalisation

Preferences now include Trip budget and Walking (A little / Some / Lots),
which start the planner; the planner form has a Walking choice. The AI gets
the budget's meaning and the walking limit. The budget's entry line uses the
verified places' real fees.

## Professional output

- **Plan B** per day: the AI's (`planB`) or indoor places in the start town,
  and what to see there if the bus is missed.
- **Before you go** on Essentials: documents and permits (Nako's Inner Line
  Permit for foreigners), cash, phone signal, roads in winter, altitude.
  Packing adds mountain gear above 2,500 m.
- **Emergency nearby** per day: 112, and the nearest hospital, police station
  and petrol pump from OpenStreetMap.
- **Running late?**: pick the delay; stops that no longer fit before dark
  move to the next day.

## Quality test set

`test/planner_quality/sample_trips.json` (25 trips: regions, seasons,
budgets, groups) and `test/planner_quality_test.dart` measure: % of timed
legs in the timetable, days failing the feasibility check, and invented
places. `flutter test test/planner_quality_test.dart` runs the offline
planner; add `--dart-define=PLANNER_QUALITY_AI=true
--dart-define=GEMINI_API_KEY=...` for the AI. `--dart-define=WRITE_BASELINE=true`
saves the baseline; later runs fail if any number gets worse. The report is
also written to `build/planner_quality*.json`.
