# Digital passport

Every city a counted trip reaches stamps the user's passport with a visa, and
the famous places inside a city (ghats, temples, forts) add their own smaller
seals around it.

## What the user sees

- **Passport book** (`/passport-stamps`, from the You tab's "City stamps"
  tile). The cover, the holder's page, observations, then one visa page per
  city. Pages turn like paper: the next page swings down from the spine and
  darkens as it bends; each turn gives a light haptic tick. With no stamps
  the book still opens, on a visa page with a dotted ring: "Your first stamp
  lands here".
- **Cover.** Pebbled green leather with a crease at the spine, a
  blind-debossed border and worn corners. Gold foil lettering (भारत · INDIA,
  पासपोर्ट / PASSPORT, TABI EXPLORER), Tabi's own compass-rose seal and the
  e-passport chip sign. The foil catches the light: a sweep across it as the
  cover appears, then the light follows the phone's tilt (accelerometer;
  off with reduced motion).
- **Paper.** Every page is security paper drawn in code: cream lit in the
  middle, a guilloche rosette and wave bands, red and blue fibres, grain,
  microprint lines, the binding's shadow with stitch holes and thread, and
  the edges of the pages underneath. The passport number is perforated down
  the free edge of every page, as tiny holes.
- **Holder page.** Laminated like a real data page (holographic bands and a
  faint repeated seal): bilingual fields (प्रकार / TYPE P, कोड / CODE TBI,
  passport number, नाम / NAME, nationality EXPLORER, date and place of
  issue), a 3 : 4 photo with the holder's initial and its faded ghost copy,
  a hand signature, and the machine-readable zone on a lighter band. The
  passport number is "T" and seven digits, made once per device.
- **Observations.** Totals (cities, spots, Explorer visas), milestone
  badges at 5, 10 and 25 cities, and regions.
- **Visa page.** "वीज़ा / VISAS" across the top, the page number in the
  corner. The city's visa stamp in the middle, its spots' seals in a
  ring around it. Spots not visited yet are faded dotted outlines with their
  names. Under the stamp: the visa ("Tourist visa") and progress ("2 / 6
  spots"), and how many more spots the Explorer visa needs.
- **Stamps.** A circle, rectangle or triangle by kind of city or spot, in its
  own ink, tilted a few degrees, with ink bleed and worn specks. Each shows
  the state (or rarity), a symbol, the name, the entry date, the visa and the
  serial number. An Explorer visa gets a gold border.
- **Stamp moment.** When something new is stamped, it comes down on a page
  with a haptic thunk, the paper shakes and an ink ring spreads: a new city
  ("Welcome to Varanasi · Tourist visa granted"), a new spot ("Assi Ghat
  stamped · 2 / 6 spots in Varanasi"), a visa upgrade or a milestone. It
  plays after finishing a counted trip (before the trip summary) and when the
  Passport tab or the book opens. Each plays once; at most four in a row.
- **Stamp details.** Tap the city stamp: the big stamp, the spot list with
  dates (✓ QR / ✓ NFC when verified on site), the city's seasonal and
  festival stamps (earned, or when they are next on), places reached, and
  "Share stamp" (an image).
- **Thunk.** The stamp moment plays a short rubber-stamp thunk
  (`assets/sounds/stamp_thunk.wav`, made in code: a low thud plus a paper
  slap) with the haptic.
- **Story share.** The share icon on a city page (or on its details) makes a
  9:16 card, 1080 × 1920: the page with the stamp and spots, the visa, the
  dates, event stamps and "explored with Tabi", for Instagram or WhatsApp
  stories through the share sheet.
- **Friends' passports.** A friend's map (`/footprint/:uid`) has a passport
  button: their totals next to yours, cities you both have, only they have
  and only you have, and their passport book (no number, no sharing).
  Passports are shared exactly like the map: only when the friend has set
  it to Friends or Public.
- **Seasonal and event stamps.** A counted visit to a city while one of its
  events is on: Dev Deepawali and Diwali in Varanasi, Taj Mahotsav in Agra,
  the kite festival in Jaipur, Kinnaur in snow. Shown under the city stamp.
- **Check-in at partner spots.** The scanner icon on the passport: scan the
  spot's Tabi QR code or tap its NFC tag. The code must be the spot's own
  and the phone must be at the spot (within the geofence, at least 250 m).
  The seal then shows "✓ QR" / "✓ NFC". Check-ins are kept on the phone
  (they work offline), once per spot per day.
- **Photo check-in.** "Use a photo you took there" on the check-in screen:
  a photo whose own metadata (EXIF GPS and date) puts it within a spot's
  geofence (at least 250 m) stamps that spot on the day it was taken, so a
  past trip can count. "✓ PHOTO" on the seal. The weakest proof (metadata
  can be edited): GPS, QR or NFC on the same spot replace it.
- **Which spot were you at?** A visit inside two overlapping spots
  (City Palace and Jantar Mantar) counts for the nearest, and the city page
  shows "Which spot were you at?" until the user picks one.
- **Regions.** Country → state → city → spot. The holder page lists the
  states stamped ("Rajasthan · 2 / 7") and the country total ("INDIA 6 /
  210 CITIES"). Every catalog city of a state stamped earns its region
  badge (gold, with a tick) and a stamp moment.
- **Backup.** Check-ins, "which spot" answers, the passport number and the
  stamps already shown are backed up to `passports/{uid}` (owner only) and
  merged back on any phone the user signs in on. Offline, the write waits
  and goes when the phone is online. Stamps themselves come from trips.

## Rules

- **Only counted trips stamp.** Stamps are worked out from
  `AdventureRepository.getCountedPlaceVisits()`: places reached (with the live
  photo) on completed trips. Trips in progress, failed or discarded don't
  count, so stamps can't be farmed. Nothing is stored for stamps themselves,
  so they work offline and never drift from the trips.
- **Hierarchy.** Country → state → city → spot. A visit inside a spot's
  geofence (50–200 m), or named like the spot within 2 km, earns that spot's
  seal and its city's stamp, however far the spot is from the city centre
  (Nako Lake stamps Kinnaur). Any other visit goes to the nearest catalog
  city within 40 km. Where geofences overlap (City Palace and Jantar Mantar
  in Jaipur), the nearest spot wins.
- **Visas.** Tourist: one trip there. Resident: two or more different trips.
  Explorer: at least 70% of the city's spots (`explorerShare`); a city with
  no spots listed can't be Explorer.
- **Rarity.** Common, Rare or Legendary, per spot and per city
  (`cityRarity`). Shown as "★ RARE" / "★★ LEGENDARY" on the stamp.
- **Events.** A window is either fixed dates (`"2026-11-24"`) or the same
  days every year (`"02-18"` to `"02-27"`, may cross New Year). Each event
  stamp is earned once, on the first counted visit while it is on.
- **Partner codes.** A code is `tabi://checkin/<spotId>?k=<key>`. Only
  SHA-256 of `"<spotId>:<key>"` is in the app (`checkInKeySha256`), so the
  app can check a code but nobody can make one from it. Make codes with
  `python3 tool/make_checkin_code.py <spotId>` and keep them private. A
  check-in counts like a visit to its spot (each day as its own trip) and
  upgrades a GPS seal to verified.
- **Sharing.** The footprint doc (`footprints/{uid}`) carries a `passport`
  list: city id, first date, trips, spot ids, event ids. The reader rebuilds
  it with their own catalog and drops anything it doesn't know. Private
  footprints carry nothing.
- **Backup merge.** Check-ins from both sides (one per spot per day, the
  stronger proof kept), answers from both (this phone's win), the original
  passport number and issue date, and every stamp seen on either phone.
- **First run.** The first time a device checks the passport it only
  remembers what is already there, so updating the app doesn't replay old
  stamps.

## How it works

| Piece | File |
| --- | --- |
| Spots, rarity, Explorer share | `assets/data/passport_spots.json` |
| Spot model, catalog, nearest-spot rule | `lib/features/passport/domain/passport_spot.dart` |
| City stamp, visa types, `buildStamps` | `lib/features/passport/domain/passport_stamp.dart` |
| Milestones, what's new (`newStampEvents`) | `lib/features/passport/domain/stamp_events.dart` |
| Catalog loading | `lib/features/passport/data/passport_catalog_repository.dart` |
| Seen stamps, passport number, issue date (SharedPreferences) | `lib/features/passport/data/passport_local_store.dart` |
| Provider | `lib/features/passport/application/passport_service.dart` |
| Stamp drawing (shapes, bleed, wear, gold) | `lib/features/passport/presentation/stamp_view.dart` |
| Book, pages, page flip, details | `lib/features/passport/presentation/passport_book_screen.dart` |
| Stamp moment, `NewStampsWatcher`, `revealNewStamps` | `lib/features/passport/presentation/stamp_moment.dart` |
| Events, windows | `lib/features/passport/domain/passport_event.dart` |
| Check-in codes, verification | `lib/features/passport/domain/passport_check_in.dart` |
| Check-in service, scan screen (QR + NFC) | `application/passport_check_in_service.dart`, `presentation/check_in_screen.dart` |
| Shared stamps, comparison | `lib/features/passport/domain/shared_passport.dart` |
| Friend's passport | `presentation/friend_passport_screen.dart` (`/passport/friend/:uid`) |
| Story card | `presentation/story_share_screen.dart` |
| Regions (state, country) | `domain/passport_region.dart` |
| "Which spot?" (overlaps) | `spotCandidates` in `domain/passport_spot.dart`, `presentation/spot_question_sheet.dart` |
| Photo EXIF | `data/photo_location.dart`, `evaluatePhotoCheckIn` in `domain/passport_check_in.dart` |
| Backup | `domain/passport_backup.dart`, `application/passport_backup_service.dart`; rules tested in `firebase_tests/firestore_passport_rules.test.mjs` |
| Thunk | `application/stamp_sound.dart`, `assets/sounds/stamp_thunk.wav` |
| Colours (paper, cover, gold, inks) | `lib/core/theme/passport_palette.dart` |
| Paper, leather, foil, laminate, perforation, emblem | `lib/core/theme/passport_paper.dart` |

## Adding spots

```json
{"id": "agra-taj-mahal", "cityId": "agra", "name": "Taj Mahal", "kind": "tomb",
 "latitude": 27.1751, "longitude": 78.0421, "radiusM": 200,
 "rarity": "rare", "aliases": []}
```

- `cityId` must be an id in `india_cities.json`; the tests check it, that ids
  are unique, radii are 50–200 m and each spot is within 100 km of its city.
- `kind` picks the seal's shape, ink and symbol: ghat, temple, fort, palace,
  tomb, garden, observatory, village, lake (others get a plain circle).
- Add other names people and maps use to `aliases`.
- Coordinates are approximate (from maps), checked 2026-12-08. First set:
  Varanasi, Jaipur, Agra and Kinnaur.

## Adding events

```json
{"id": "varanasi-diwali", "cityId": "varanasi", "name": "Diwali in Kashi",
 "kind": "festival", "rarity": "rare",
 "windows": [{"from": "2026-11-06", "to": "2026-11-10"}]}
```

Festivals that follow the lunar calendar need each year's dates added
(checked 2026-12-08: Diwali 6–10 Nov 2026 and 27–31 Oct 2027, Dev Deepawali
24 Nov 2026). `kind` picks the symbol: festival, fair, kite, snow.

## Setting up check-in (platforms)

- Android: `android.permission.NFC` (NFC hardware optional) is in the
  manifest; the camera permission was already there.
- iOS: `NFCReaderUsageDescription` in Info.plist and
  `Runner/Runner.entitlements` (NFC tag reading, NDEF and TAG), set as
  `CODE_SIGN_ENTITLEMENTS`. The App ID also needs the NFC Tag Reading
  capability (Xcode → Signing & Capabilities). iOS NFC needs an iPhone 7 or
  later; QR works everywhere.
- Packages: `mobile_scanner`, `nfc_manager`, `nfc_manager_ndef`, `crypto`.

## Known limits

- **Photo check-in on Android.** Android's photo picker can remove a photo's
  location before the app sees it; then the photo is refused with "no
  location saved". iPhone keeps it.
- **Friends' passports are not verified by the server.** Each phone writes
  its own footprint doc, so a determined user could fake theirs. Trips live
  only on the phone, so the server has nothing to check them against;
  verifying would mean uploading trips. Fine for comparing with friends, not
  for prizes.
- **Monetisation** (premium covers, custom inks) is still an open question.

## Next steps

- Next years' festival dates, and more cities' spots and events.
- Hand-drawn art for the biggest cities.
- Partner programme: who gets codes, and printing QR plaques / NFC tags.
