# Digital passport

Every city a counted trip reaches stamps the user's passport with a visa, and
the famous places inside a city (ghats, temples, forts) add their own smaller
seals around it.

## What the user sees

- **Passport book** (`/passport-stamps`, from the Passport tab's "City
  stamps" tile). A green-and-gold cover, the holder's page, then one page per
  city. Pages turn like paper: the next page swings down from the spine.
- **Holder page.** Name and photo initial, a passport number ("T" and seven
  digits, made once per device), date of issue, totals (cities, spots,
  Explorer visas), milestone badges at 5, 10 and 25 cities, and a
  machine-readable zone at the bottom.
- **City page.** The city's visa stamp in the middle, its spots' seals in a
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
  dates, places reached, and "Share stamp" (an image).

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
| Colours (paper, cover, gold, inks) | `lib/core/theme/passport_palette.dart` |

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

## Next steps

- Thunk sound with the stamp moment.
- Share a whole passport page in Instagram-story format.
- Friends' passports, side by side.
- Seasonal and event stamps (Varanasi at Diwali).
- QR or NFC check-in at partner spots; a photo with location metadata.
- More cities' spots; hand-drawn art for the biggest cities.
