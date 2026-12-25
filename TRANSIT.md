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
- **Essentials → Going home: where to get on.** The traveller picks the town
  they'll leave from and sees every direct bus home, the nearest stop to
  board each, the taxi to that stop, and the other places the bus stops.
  From Chitkul or Sangla it says there's no need to go to Reckong Peo: the
  3:30 PM bus from Chitkul passes Sangla and Karcham. The way home is
  planned from where the last day ends, not from the trip's base.
- **Essentials → You can get off at …** When the way there goes past the
  turning and comes back (Karcham for Sangla, 24 km before Reckong Peo), it
  says where to get off and what's left by bus or shared taxi. It comes from
  the road distances, so it works for any road in the timetable.
- **Essentials → Where to catch transport near …** For any place in India:
  the nearest bus stands, taxi stands, railway stations, airports, metro,
  ferries and ropeways, by road, each marked as on the way home or out of
  the way. Where no bus stand is close it names what goes the last stretch.
- **Home → Getting around.** The trip's next ride by any transport (time,
  boarding point, fare), today's way back, and the next departures from the
  traveller's town: buses, shared jeeps, trains and flights with fixed times.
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
  Chandigarh ↔ Dharamshala, Manali ↔ Kaza (June to October only), and from
  December 2026 Delhi: the overnight HRTC Volvo to Manali and buses to
  Chandigarh about every half hour.

## How it works

| Piece | File |
| --- | --- |
| Timetable data | `assets/data/transit_india.json` |
| Models (stop, service, trip, journey) | `lib/features/transit/domain/transit.dart` |
| Search (direct, up to 2 changes, last bus, suggestion) | `lib/features/transit/domain/transit_index.dart` |
| Loading + Riverpod providers | `lib/features/transit/data/transit_repository.dart` |
| Per-day advice, trip base, suggested legs | `lib/features/transit/domain/day_transit_advice.dart` |
| Where to board on the way, and stands not worth a taxi | `lib/features/transit/domain/boarding_points.dart`, `presentation/boarding_points_card.dart` |
| Stands and stations near any place | `lib/features/transit/domain/nearby_hubs.dart`, `data/nearby_hubs_service.dart`, `presentation/nearby_hubs_section.dart`, `presentation/any_place_transport.dart` |
| Next ride and next departures on Home | `lib/features/transit/domain/next_departures.dart`, `presentation/home_transport_card.dart` |
| When to leave, nights, office leaves | `lib/features/planner/domain/trip_timing.dart` |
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
  class first: Himmani / deluxe / AC; on a budget trip the cheaper one
  first, by the long ride's fare); otherwise the shortest door to door.
  For Chandigarh → Kalpa that's the 5:50 PM Himmani (₹953), or the 6 PM
  ordinary (₹870) on a budget, then the morning shuttle up from Peo.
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
  A frequent intercity bus (`"mode": "bus"`, Delhi ⇄ Chandigarh every half
  hour) uses it too: it stays a bookable bus (only shared jeeps are "pay on
  board"), and a journey that starts with it takes the latest run that
  still makes the connection (`_leaveLate`), not the first of the day.
- `fareInr` is for the whole route; part of a route shows no fare, or
  "up to" the whole route's fare where to get on is shown.
- `"estimated": true` on a call: the time there isn't published for this bus
  but worked out from other listings on the same road. The app shows "≈" and
  says to be there 30 minutes early.
- `"roadside": true` on a stop: a place on the highway where buses pick up
  (Karcham bridge, Tapri). Nobody is told to change buses there.
- `checkedOn` on a service: when it was checked, if later than the file.
- An `approximate` service is never the reason to tell someone to skip a
  bigger bus stand.
- A service that names an unknown stop is skipped when loading (the tests
  check that none is).
- Add stop names people use to `aliases` ("recong peo", "isbt 43").
- Set `approximate` unless the time comes from HRTC or a booking listing,
  and update `checkedOn` at the top.

## Data caveats

Timings come from HRTC booking partners (redBus, AbhiBus, Goibibo) and
traveller guides, checked 2026-12-08. The Delhi stop (ISBT Kashmere Gate)
and its buses were added 2026-12-10 and are approximate: HRTC Himsuta Volvo
to Manali (5:30, 7 and 8 PM, about 13 h; back at 6 PM) and Delhi ⇄
Chandigarh about every 30 minutes. They change with the season, and winter
snow can cancel buses; the app says so wherever it shows times. HRTC is
trialling a live bus tracking system (RTPIS); when it has a public feed, it can
replace or refresh this file.

Kinnaur's buses home were checked again on 2026-12-24. redBus listed, for 25
December: HRTC-194 Chitkul 15:30 → Chandigarh 07:00, ₹923 (also for 4 January
2027), and four HRTC buses from Reckong Peo at ₹870 (06:00, 07:15, 11:30,
15:00), which replace the old 06:15 deluxe. It listed no bus from Sangla, so
the app says to ask at Sangla bus stand. Times at Rakcham, Sangla, Karcham and
Tapri are estimates; guides put the Chitkul bus at Sangla between 5 and 5:30
PM. The 7 AM from Sangla is known only from guides. FlixBus and zingbus fares
change by date, so none is stored. Road distances are from OpenStreetMap.

Stands, stations and airports near a place come from OpenStreetMap, bundled in
`assets/data/transport_hubs.json` (about 18,500 places in India, 24 December
2026) so they show at once and without internet. The public map servers were
too slow and too often down to ask from the phone. Rebuild the file every few
months: `python tool/build_transport_hubs.py <empty folder>`. Distances are by
road from OSRM when there's internet, and kept for 60 days; otherwise a
straight line, which the app says.

The map has no times or fares, so none are shown: there's a link to live times
instead. Ticket counters, auto stands, goods sidings and airstrips are left
out (`hubTypeOf`). A taxi stand is called "shared" only when its name says so.
An airport on the map may have no flights, so each says "check flights run",
and air force fields say passenger flights may not run at all.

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

## Verified places (`assets/data/places_himachal.json`, `places_india.json`)

Like the timetable, but for places: name, aliases, coordinates, altitude,
opening hours (OpenStreetMap format), entry fee, visit minutes, best months,
`indoor` (for Plan B), `priority` (1 = highlight, 3 = if there's time),
`permit`, `winterRisk`, source and `approximate`. Kinnaur first (Kalpa, Peo,
Sangla, Rakcham, Chitkul, Nako). The planner sends the places near the
destination to the AI with the rule "use only these", then matches every stop
(`groundDay`): a match takes the data's name, position, hours, fee and visit
time; a stop in a covered area with no match is labelled **AI suggestion**.
Stops show ✓ Verified, ≈ Approximate details, or AI suggestion.

`places_india.json` adds the big sights elsewhere with their weekly
closures, hours and aarti times (Taj Mahal closed Fridays, Red Fort and
Akshardham closed Mondays, Sarnath Museum closed Fridays, Victoria Memorial
galleries closed Mondays, Amber Fort, Hawa Mahal, Kashi Vishwanath darshan
breaks, the evening Ganga Aarti, Dashashwamedh Ghat). Each entry has
`source`, and the file has `checkedOn`; all are `approximate`. Both files load
into one catalog (`PlaceCatalogRepository.assetPaths`).

## Feasibility (`day_feasibility.dart`)

Each day becomes a timeline from 9 AM (or 30 minutes after sunrise): travel
by road (× 1.3, or × 1.6 and slower in the hills, plus 10 minutes to find a
cab; on foot up to the traveller's walking limit), timed buses wait for their
departure, 15 minutes between stops.

- **Journeys there and home.** Day 1 starts after the journey there gets in
  (`journeyArrival`): after a night on the road, not before 9:30 AM and two
  hours after arrival; otherwise an hour after. The last day ends an hour
  before the journey home leaves (`dayEndBeforeDeparture`). After a journey
  of 6 hours or more, Day 1 keeps at most two stops (`lightFirstDay`).
- **End of day.** In the hills (start town, night's town or a place above
  1,000 m): sunset + 30 minutes (7 PM without a date). Towns and cities run
  to 9 PM (`cityEveningEnd`) for aartis, bazaars and dinner. Sunrise and
  sunset are worked out on India's clock (IST), whatever the phone's zone.
- **Lunch and time of day.** Once the day passes 12:30, a 45-minute lunch
  comes before the next stop (a food stop counts; free time before an
  evening place counts). Stops are ordered Morning → Afternoon → Evening →
  Night (`inSlotOrder`); an evening stop isn't reached before 4:30 PM, and a
  place that only opens in the evening is an evening stop.
- **Opening hours.** A stop reached up to two hours before it opens waits at
  the gate (`opensSoonAfter`). A place shut all day (`closedAllDay`) moves to
  a day when it's open, or is left out with the reason.
- **Altitude.** Above 3,000 m, no more than ~500 m higher a night; the
  warning names towns on the timetable to sleep in on the way
  (`acclimatisationStops`, e.g. Kalpa or Nako before Kaza).
- Also: the last bus back (from the bus advice) and winter risks.

New plans are fixed automatically: the best order (all orders up to 6
stops), then the least important stops move to a day with room, or are left
out with a note. The day shows "This day may not work" with a **Fix this
day** button; arrival times (and "after lunch") show on each stop.

## Requests typed as text (`trip_request_parser.dart`)

"kal se 3 din Kasol, 4 log, budget 8k per head" is read with plain rules:
days (din / days / nights / weekend / a week, Hindi number words), start
(aaj, kal, parso, weekdays, "18 dec", "25/12"), people (log, people, hum 3,
solo, couple, family), ₹ budget (k / hazaar / lakh; per head vs total),
food (veg, Jain, non-veg) and the start ("Delhi se", "from Delhi", "Delhi to
Manali"). What's left is the place. The form shows "Understood: …"; a city
picked from the list is never re-read. A place that can't be found is an
error (`DestinationNotFound`), never a plan for New Delhi.

## Trains (`route_modes.json`)

Besides Himachal: 22436 Vande Bharat to Varanasi (not Thursdays: routes can
have `days`), 12560 Shiv Ganga Express (daily, overnight, to Banaras
station), 12002 Shatabdi to Agra and 12015 Shatabdi to Jaipur, each with
`source` and `checkedOn`. Trains carry their `classes` (cheapest first); the
leg suggests one for the trip's budget (`trainClassFor`) and says how to get
a seat (`trainBooking`: book early, waitlist, Tatkal the day before at 10 AM
for AC). With no timetable bus, a suggested timed train is saved as the
journey there (`journeyThere`). A bus after a train leaves at least 45
minutes after it gets in (`connectionMinutes`), else the next one, with the
wait shown.

## Seasons (`assets/data/travel_seasons.json`)

Fog on the northern plains (Dec–Jan), monsoon roads in Himachal and
Uttarakhand (Jul–Sep), heat in Rajasthan, Delhi and Agra (Apr–Jun), the
year-end hill rush and national-holiday crowds, by rough lat/lng boxes and
months or dates, each with `source`. Shown on the trip's dates card and sent
to the AI.

## Personalisation

Preferences now include Trip budget and Walking (A little / Some / Lots),
which start the planner; the planner form has a Walking choice. Under
**Tailor it**: people, elders or small kids (at most two stops a day, short
walks), ₹ budget per person, food (veg / Jain / non-veg), own car (no bus or
train legs) and the language (English, Hinglish, Hindi). The AI gets the
dates and weekdays, arrival and departure times, people, ₹, food and the
season's alerts (`tripFactsForPrompt`); all of them are in the plan cache key.

Budget: hotel nights are days − 1 (none for a day trip); food, cabs and
tickets are per day; the entry line uses the verified places' real fees; a ₹
budget per person is compared ("Fits your budget" / "About ₹X over").

## Professional output

- **Plan B** per day: the AI's (`planB`) or indoor places in the start town,
  and what to see there if the bus is missed.
- **Before you go** on Essentials: documents and permits (Nako's Inner Line
  Permit for foreigners), cash, phone signal, roads in winter (hill towns,
  1,000 m and up), altitude, and Money & time: shared jeeps and local buses
  that run between the trip's towns, union taxi rates, weekend crowds, and
  check-in (12 PM) / checkout (11 AM) against the journeys
  (`money_time_tips.dart`). Packing adds mountain gear above 2,500 m.
- **Emergency nearby** per day: 112, and the nearest hospital, police station
  and petrol pump from OpenStreetMap.
- **Running late?**: pick the delay; stops that no longer fit before dark
  move to the next day.

## Quality test set

`test/planner_quality/sample_trips.json` (37 trips: regions, seasons,
budgets, groups, the 8 planner-audit cases and 4 for the Indian money and
time rules) and
`test/planner_quality_test.dart` measure: % of timed legs in the timetable
(trains and flights against the route table), failing days (too long or a
place closed), warning-only days (last bus, altitude, season), days with
any issue, closed stops, days without lunch, packed arrival days, hotel
nights where an overnight journey ran (`missedOvernight`), and invented
places (the app's passport spots aren't counted as made up).
`flutter test test/planner_quality_test.dart` runs the offline planner; add `--dart-define=PLANNER_QUALITY_AI=true
--dart-define=GEMINI_API_KEY=...` for the AI. `--dart-define=WRITE_BASELINE=true`
saves the baseline; later runs fail if any number gets worse. The report is
also written to `build/planner_quality*.json`.

## Planner audit (December 2026)

`PLANNER_AUDIT.md` has the flow, the problems found and the fix plan;
`test/planner_audit_test.dart` prints the eight audit plans in full.
Offline numbers on the original 25 trips, before → after:

| | before | after |
|---|---|---|
| Legs verified | 100% (19/19) | 100% (20/20, trains checked against the route table) |
| Days with any issue | 25 / 82 | 6 / 82 |
| Failing days (too long, closed) | not split | 2 |
| Invented places | 11 | 0 |

Most of the old failures were sunset worked out on the CI machine's UTC
clock. "Invented" now leaves out the app's passport spots (real, checked
places). All 33 trips: legs 100% (31/31), failing days 3, warning-only
days 5, closed stops 0, days without lunch 0, invented 0.

December follow-ups (PLANNER_AUDIT.md, section 7): the same 33 trips now
have 1 failing day and 7 days with any issue; all 37 trips: legs 100%
(41/41), failing days 1/120, days with any issue 8/120, hotel nights where
an overnight journey ran 0, invented 0
(`test/planner_quality/baseline.json`; the test fails if any gets worse).

