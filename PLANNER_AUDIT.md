# Trip planner audit (December 2026)

How a plan is made today, what a real Indian traveller would trip over, and
the order to fix it in. Plans were read from `test/planner_audit_test.dart`
(eight traveller cases) and the quality test, run in CI. Without a Gemini
key in CI, both use the **offline rules planner**, so the AI's own wording
wasn't seen; the problems below are in the code every plan goes through.

## 1. Flow map

1. **Form** — `trip_planner_screen.dart` builds `PlannerInput`: destination
   (or city id / coordinates), days, from, start date, companion, pace,
   budget (Budget / Moderate / Luxury), walking, interests, language
   (English or Hindi). Preferences prefill budget and walking.
2. **Cache** — `TripPlannerService.generatePlan` → `_readCachedPlan(cacheKey)`;
   the key is destination, days, companion, pace, budget, language,
   interests.
3. **Where** — `_resolveDestination`: city id → `CityRepository.searchCities`
   → `PlaceSearchService.search` → otherwise **New Delhi**.
4. **How to get there** — `transitFor`: `TransitIndex.forMonth`,
   `matchStop` (from / to), `recommended` there and back, `servicesNear`
   (60 km), and `availableModes` (`route_modes.dart`) for trains, flights
   and taxi.
5. **Places** — `_fetchGroundingPlaces`: `NearbyPlacesService.ensureFresh`
   (4 s) plus saved places within 40 km; verified places within 60 km.
6. **Plan** — `_generateWithGemini` (places list + `transitPromptSection` +
   `placesPromptSection`; user message: days, companion, pace, budget
   label, walking, interests, from, language) → `ItineraryRepairer`.
   Without AI: `_generateRulesBasedPlan` / `_rulesDay`, with
   `_createDefaultPlaces` when nothing is nearby.
7. **Check facts** — `_asNewTrip`: per day `verifyLegs` → `groundDay`
   (`stop_grounding.dart`) → `withLegsAnchored`; Day 1 gets
   `TripTransit.arrivalTip`; `gettingThere` / `returnJourney` from the
   bus timetable only.
8. **Make it fit** — `autoFixPlan` → `checkDay` (`contextForDay`,
   `scheduleDay`: start max(9 AM, sunrise + 30 min), end sunset + 30 min or
   7 PM) → `autoFixDay` (reorder, move, drop).
9. **Show** — `itinerary_detail_screen.dart` (timeline and arrivals,
   `transitNotesForDay`, sun times, `planBFor`, emergency, `replanForDelay`)
   and `trip_essentials_view.dart` (Getting there, `estimateBudget`,
   `packingListFor`, `beforeYouGo`, stays, `seasonNote`).

## 2. Baseline (offline, 25 sample trips, CI)

| Metric | Value |
| --- | --- |
| Legs verified against the timetable | 100% (19/19) |
| Failing days | 25 / 82 |
| Invented places | 11 |

Why days fail: `tooLong` 24, `closed` 2, `altitude` 2. Almost all of the
`tooLong` are one bug (B5): CI runs in UTC, so every dated day "ends" at
about 12:15.

## 3. What the eight plans looked like

- **Chandigarh → Kalpa, 4 days, Dec** — good bus (5:50 PM Himmani, shuttle
  up from Peo), cash and signal per town. But Day 1 starts sightseeing at
  9 AM after a night on the bus; places are made up ("Kinnaur Grand
  Promenade"); stay is billed for 4 nights; ₹12k each can't be entered.
- **Delhi → Manali weekend** — suggests the 7:15 PM Shatabdi to Chandigarh
  then the 10 PM Volvo: the train arrives at 10:35 PM, after the bus has
  left. No direct Delhi Volvo in the data; Getting there stays empty.
- **Delhi → Varanasi with parents 60+** — no way there at all (no Delhi–
  Varanasi trains in the data); no evening Ganga aarti; no veg option.
- **Jaipur in May, solo woman** — outdoor stops from 9 AM to 2 PM in May
  heat; no "go early / late"; no stay or late-arrival advice.
- **Agra on a Friday** — nothing knows the Taj Mahal is shut on Fridays
  (only the AI's guess).
- **Spiti in January** — "You arrive around 5:30 PM after the overnight bus:
  keep the morning easy" (it's a 23-hour trip arriving at dusk), while
  Day 1 has stops from 9:15 AM; altitude warning (+3,479 m) shown but the
  plan doesn't change.
- **Shimla, 15 August, by car** — "by car" can't be chosen; Day 1 starts at
  9:18 AM though the bus arrives at 10:17 AM; no long-weekend traffic or
  monsoon warning.
- **"kal se 3 din Kasol, 4 log, budget 8k per head"** — the whole sentence
  becomes the destination, quietly planned around New Delhi: "kal se 3 din
  Kasol, 4 log, budget 8k per head Grand Promenade".

## 4. Problems

| # | Issue | What the user sees | Root cause | Severity |
| --- | --- | --- | --- | --- |
| B1 | Days ignore arrival and departure | Sightseeing while still on the bus (Shimla 9:18 AM vs arriving 10:17; Kaza 9:15 AM vs 5:30 PM); last day ignores the 3:30 PM bus home | `checkDay` starts every day at 9 AM; arrival only in the `arrivalTip` text | blocker |
| B2 | Free text / Hinglish | Plan for a place called "kal se 3 din Kasol…" around New Delhi | `_resolveDestination` falls back to New Delhi; no parser | blocker |
| B3 | Made-up places when the AI is off | "Kalpa Grand Promenade", "Heritage Core", generic food lines | `_createDefaultPlaces`, `_rulesDay` | blocker |
| B4 | Impossible connection | Train arrives 10:35 PM, bus left at 10 PM | `availableModes` → `BusLookup.bestBus` ignores the arrival time | blocker |
| B5 | Sunset in the phone's time zone | On a phone not on IST (and in CI) every day "ends" at noon; auto-fix drops stops | `checkDay` and the sun row pass `date.timeZoneOffset` instead of IST | blocker (metrics), wrong (users abroad) |
| W1 | Dusk rule is the same everywhere | Evening aarti and markets would be flagged and moved | `checkDay` end = sunset + 30 min | wrong |
| W2 | No closure data | Taj on Friday, museums on Monday, temples closed midday, aarti times: only the AI's guess | no data file outside Kinnaur | wrong |
| W3 | Prompt and cache miss the trip's facts | AI doesn't know the month, arrival time, people, ₹ budget, food; a December plan is reused in May, a Chandigarh plan for Delhi | user message in `_generateWithGemini`; `cacheKey` | wrong |
| W4 | Budget | One night too many (and overnight journeys billed as hotel nights); people guessed from companion; no ₹ budget to compare with | `estimateBudget`; `PlannerInput` | wrong |
| W5 | Long journeys called "overnight" | "keep the morning easy" for a 5:30 PM arrival | `TripTransit.arrivalTip` | wrong |
| W6 | Altitude warns but doesn't help | No acclimatisation night offered (Peo / Kalpa before Kaza) | `checkDay` only warns | wrong |
| W7 | Transport coverage | No Delhi Volvos (Kashmere Gate, Majnu ka Tilla); no Delhi–Varanasi / Agra / Jaipur trains; train and flight journeys never saved as the trip's legs | `transit_india.json`, `route_modes.json`, `transitFor` | wrong |
| W8 | Advice that's wrong locally | "Use Uber/Ola" in hill towns; "hotels and HRTC ask for ID" in Varanasi | `safety_tips.dart`, `before_you_go.dart` | wrong |
| W9 | Trains look certain | No class by budget (SL / 3A / 2A / CC), no waitlist / Tatkal warning | `route_modes.dart` legs | wrong |
| W10 | Season and crowds | Fog, monsoon landslides and heat only as one generic line; nothing for long weekends or festivals | `seasonNote`; no data | wrong |
| A1 | No meals, check-in or check-out | Lunch never planned; nothing about 12 PM check-in or 11 AM checkout | `scheduleDay` | awkward |
| A2 | Time of day ignored | An "Evening" market at 12:27 PM | `scheduleDay` is first-come | awkward |
| A3 | Language | English or Devanagari Hindi only; robotic lines | prompt; rules strings | awkward |
| A4 | Form asks the wrong things | Can't give people, ₹ per head, veg / Jain, own car, elders / kids | `PlannerInput`, form | awkward |
| A5 | Last mile | No auto / e-rickshaw / shared taxi; taxi range without "bargain / union rates" | `day_transit_advice.dart` | awkward |
| A6 | Metric mixes warnings with failures | Season and last-bus notes count as a failing day | `measurePlan` | awkward |
| P1 | Wording | "1 Days in Agra", "Day 4 Exploration", "…Monastery are under a roof" | rules titles, `planBFor` | polish |

## 5. Fix plan

Deterministic code and data first; the prompt only for tone and order.
New facts go in data files with `source`, `checkedOn` and `approximate`.

**Stage 1 — blockers**
1. IST for Indian places in `checkDay` and the sun row (B5).
2. Arrival- and departure-aware days (B1): Day 1 starts after arrival plus
   time to freshen up (overnight arrival: rest until about 10 AM, check-in
   around 12 PM); afternoon arrival gets a light evening; the last day ends
   at checkout / before the journey home. New metric: stops before arrival
   or after departure.
3. Connections that work (B4): a bus after a train must leave at least
   30 min after it arrives, else the next day's bus.
4. No made-up places (B3): the rules planner uses only curated and saved
   places; with too few, fewer stops and a clear "explore when you're
   there" — never invented names. Metric: invented places = 0 offline.
5. Free text and Hinglish (B2): a parser for days, start ("kal", "parso",
   dates), people ("4 log"), budget ("8k per head") and the place; never
   fall back to New Delhi silently.

**Stage 2 — wrong**
6. End of day by region and place: strict in hills and remote roads;
   cities until about 9 PM, with evening places (aarti, bazaars) allowed
   after dark (W1).
7. `assets/data/place_hours_india.json`: weekly offs, midday temple
   closures and aarti times for the big places (Taj, Agra Fort, Red Fort,
   Jaipur forts, Kashi Vishwanath, Dashashwamedh aarti…), joined in
   grounding. Metric: stop on a closed day (W2).
8. Prompt and cache with the trip's facts: dates and season, arrival,
   people, ₹ per head, food (W3).
9. Budget: nights from the journeys, people and ₹ per head from the user,
   "fits / over by ₹X", what isn't included (W4).
10. Transport data: Delhi as a stop with the Volvos to Manali and
    Dharamshala; Delhi–Varanasi / Agra / Jaipur trains; train and flight
    journeys saved as legs; class by budget; "check availability; book
    early / Tatkal" (W7, W9).
11. `assets/data/travel_seasons.json`: fog (north plains, Dec–Jan),
    landslides (Himachal / Uttarakhand, Jul–Sep), heat (Rajasthan,
    Apr–Jun: outdoor stops early and late), long weekends and festivals
    with traffic and price warnings (W10).
12. Long journeys and altitude: correct arrival wording; offer an
    acclimatisation night before high places; winter road warnings
    (W5, W6).

**Stage 3 — awkward**
13. Meals, check-in and check-out in the timeline; respect the time of
    day; fewer stops with elders and kids. Metrics: meal gap over 5 h,
    Day 1 too packed after overnight travel (A1, A2).
14. Form: people, ₹ per head, food (veg / Jain / non-veg), how you travel
    (bus / train / own car), elders or kids; interests under "More" (A4).
15. Local advice per town: last mile, "Ola / Uber don't work here",
    "bargain / union rates", ID and safety tips that fit the place and
    the traveller (A5, W8).
16. Split the metric: failing (too long, closed, before arrival) vs
    warnings (season, last bus, altitude) (A6).

**Stage 4 — polish**
17. Friendlier wording and an English / Hinglish choice; a one-line day
    summary; grammar fixes (A3, P1).

**Tests**: the eight cases join `sample_trips.json` (the test's 20–30 range
widens); new metrics are added; the baseline is only updated when numbers
improve. To check the AI's own plans, add `GEMINI_API_KEY` as an Actions
secret and run the audit with `PLANNER_QUALITY_AI=true`.

## 6. What was done (all four stages)

| # | Fix | Where |
|---|---|---|
| B1 | Day 1 starts after the journey gets in; the last day ends an hour before the journey home | `journeyArrival`, `dayStartAfterArrival`, `dayEndBeforeDeparture` |
| B2 | Hinglish / free-text requests read with rules; "Understood: …" on the form; unknown place is an error, not New Delhi | `trip_request_parser.dart`, `DestinationNotFound` |
| B3 | Offline plans use only real places (saved, verified, passport spots); no made-up names | `_rulesDay`, `withCurated` |
| B4 | A bus after a train leaves ≥ 45 min after it gets in, with the wait shown | `availableModes`, `bestBus(after:)` |
| B5 | Sunrise / sunset on IST | `checkDay`, sun row |
| W1 | Cities run to 9 PM, hills to dusk; evening places wait for evening | `cityEveningEnd`, `slotStart`, `opensOnlyInEvening` |
| W2 | Weekly closures, hours, aarti times; wait for opening; move a place shut that day | `places_india.json`, `opensSoonAfter`, `closedAllDay` |
| W3 | Prompt and cache key carry dates, arrival, people, ₹, food, season | `tripFactsForPrompt` |
| W4 | Nights = days − 1; food / cabs / tickets per day; ₹ target compared | `estimateBudget`, `targetNote` |
| W5 | Honest arrival wording | `arrivalTip` |
| W6 | Acclimatisation towns named | `acclimatisationStops` |
| W7 | Delhi → Varanasi (Vande Bharat, Shiv Ganga), Agra, Jaipur trains; a timed train saved as the journey there | `route_modes.json`, `journeyThere` |
| W8 | HRTC / ID / cab advice fits the place | `before_you_go.dart`, `safety_tips.dart` |
| W9 | Train class by budget; book early / waitlist / Tatkal | `trainClassFor`, `trainBooking` |
| W10 | Fog, monsoon roads, heat, year-end and holiday rushes | `travel_seasons.json` |
| A1–A2 | Lunch break, time-of-day order, light Day 1 after a long journey | `scheduleDay`, `inSlotOrder`, `lightFirstDay` |
| A3 | English / Hinglish / Hindi, friendlier prompt | planner form, prompt |
| A4 | People, elders or kids, ₹ per person, food, own car | planner form, `PlannerInput` |
| A5 | Local cab advice (union rates, autos, shared jeeps) | `safety_tips.dart` |
| A6 | Failing vs warning days, plus closed stops, days without lunch, packed arrival days | `plan_quality.dart` |
| P1 | "1 day in Agra", "… is indoors" | `tripTitle`, `planBFor` |

Not done then: Delhi as a stop in the bus timetable (done in December,
section 7), festivals with moving dates (Diwali, Holi), and saving
flights as the journey there. The AI planner's own numbers need the
`GEMINI_API_KEY` Actions secret.

### Numbers (offline, CI)

Original 25 trips, before → after: legs verified 100% (19/19) → 100%
(20/20); days with any issue 25/82 → 6/82; failing days (too long or
closed) 2; invented places 11 → 0. All 33 trips (with the 8 audit cases):
legs 100% (31/31), failing days 3/106, warning-only days 5, closed stops 0,
days without lunch 0, invented 0. Saved as
`test/planner_quality/baseline.json`.

## 7. December follow-ups

Seven follow-ups on top of sections 1–6 (no XP, rewards, achievements,
group chat or creator mode came back). Each: root cause → fix → test.

1. **Back from a search result lost the search.** Search was a modal sheet
   closed before opening a result, and the planner replaced its own page
   with the itinerary. → Search is a page (`/search`, `SearchScreen`) that
   results and "Plan a trip" push on top of; the query and results live in
   `searchSessionProvider`; the planner pushes the itinerary
   (`showGeneratedTrip`). Back: itinerary → planner → place → Search, same
   query. Test: `search_back_navigation_test.dart`.
2. **Reorder controls on the Plan page.** The stop card
   (`_StopRow` in `itinerary_detail_screen.dart`) had no handle: moving a
   stop meant opening its sheet for "Move earlier / later". → One clear
   way: "Reorder" switches the list to drag handles (48 dp, inside each
   card, labelled "Drag to move …"); "Done" goes back to the chevrons.
   Test: 360 × 640 at 1.3× text with long names, handles inside the cards,
   a drag changes the order (`itinerary_screen_test.dart`, "reorder").
3. **No trip summary.** → `TripSummary` / `TripSummaryLine`: "3 days · 2
   nights (+2 on the bus) · Leave Fri 9:15 PM (HRTC Volvo from ISBT 43) ·
   Back Tue 6:30 AM", in English, Hinglish or Hindi. Nights are the budget
   estimate's; times come from the saved journeys; without one, "Choose how
   you'll travel" opens Getting there. On the itinerary header, the share
   text and the share card. Test: `trip_summary_test.dart`.
4. **Budget.** The form defaulted to Moderate. → Budget unless a saved
   preference says otherwise; Essentials → Budget changes the level and the
   ₹ per person, and the estimate, the train class and the stays follow at
   once and are saved on the trip (the cache key already has the budget).
   Test: `budget_edit_test.dart`.
5. **"21 places vs 8".** → Before planning, the place page says "21 places
   here · about 9–12 fit comfortably in 3 days · all of them need about 6
   days" (`fitLine`, `placesThatFit`). After planning, "Not in this plan
   (13)" grouped by reason from the planner's own data: closed on the trip
   dates, off season or road closed, permit or a full day, too far from the
   route, not enough time (`leftOutPlaces`); each with "Add to Day N"
   (feasibility re-checked, a warning if the day no longer works) and "Save
   for next trip". Test: `left_out_places_test.dart`.
6. **Indian money and time rules.** On budget and moderate trips an
   overnight bus or train wins over a day journey or a flight, with "saves a
   hotel night (about ₹400–900 per person) and a day"; journeys are labelled
   Cheapest / Fastest / Best value per person (fares only where listed; a
   taxi shared by four); the class follows the budget (SL / 3A / 2A; the
   cheaper overnight bus on a budget); the rules planner keeps nearby places
   on the same day and puts places that shut by 5 PM first; Before you go
   has "Money & time" (shared jeeps and local buses that run between the
   trip's towns, union rates, weekend crowds, check-in 12 PM / checkout
   11 AM against the journeys); the prompt says the same. Day 1 still starts
   after arrival (`dayStartAfterArrival`). New metric: a hotel night where
   an overnight journey ran (`missedOvernight`). Four sample trips: Chandigarh
   → Manali on a budget, Delhi → Varanasi moderate, Delhi → Manali by the
   overnight Volvo, Delhi → Kalpa via Chandigarh. Test: `india_rules_test.dart`.
7. **Modes that don't exist.** Hubs up to 400 km counted, so Kalpa "had"
   trains and flights; booking links always offered IRCTC and flights. →
   `maxHubRoadKm` 200; Delhi in the bus timetable (HRTC Volvo to Manali,
   Chandigarh every half hour, taken as late as still makes the
   connection); Varanasi airport. One why-line: "No trains or flights go to
   Kalpa; the nearest are Shimla station, 245 km, and Chandigarh airport,
   345 km." "No buses" only when the timetable covers both places. Booking
   links, the budget line, the packing list, the season note and the prompt
   name only real modes. Test: `transport_modes_exist_test.dart` (Kalpa /
   Kaza no flight, Chitkul no train, Varanasi train and flight).

Every fact comes from the data files (`source`, `checkedOn`,
`approximate`): the new Delhi buses are marked approximate.

### Numbers (offline, CI)

| | before (33 trips) | after (same 33) | all 37 |
|---|---|---|---|
| Legs verified | 100% (31/31) | 100% | 100% (41/41) |
| Failing days (too long, closed) | 3 / 106 | 1 / 106 | 1 / 120 |
| Days with any issue | 8 / 106 | 7 / 106 | 8 / 120 |
| Closed stops, days without lunch, packed arrival days | 0, 0, 0 | 0, 0, 0 | 0, 0, 0 |
| Invented places | 0 | 0 | 0 |
| Hotel night where an overnight journey ran | – | 0 | 0 |

Two Kinnaur days stopped running past the journey home now that a day's
places are grouped by area (and places that shut early go first). The
Delhi → Manali audit trip now goes by the overnight HRTC Volvo from Delhi
both ways (it was the 7:15 PM Shatabdi to Chandigarh and a 3:40 AM bus),
and budget Kinnaur trips take the ₹870 ordinary overnight bus instead of
the ₹953 Himmani. The one failing day left is Kinnaur summer,
family, Day 5 (too much before the 2:30 PM journey home). Saved as
`test/planner_quality/baseline.json`.

Not done: festivals with moving dates, flights as a saved journey there
(no flight times in the data), train fares (so Cheapest / Best value
compare buses and taxis only), Hinglish and Hindi for the new labels (the
summary line and the AI text follow the plan's language; the app has no
translation layer yet), and the AI planner's own numbers (needs the
`GEMINI_API_KEY` Actions secret).
