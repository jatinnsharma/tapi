# Search, area pages and place photos

## What the user sees

- **Search is a page** (`/search`, pushed from Explore's search bar), not a
  sheet: opening a result or "Plan a trip" pushes on top of it, so Back
  returns to Search with the same query and results
  (`searchSessionProvider` keeps them). After a plan is generated, Back
  goes itinerary → planner form → place page → Search.
- **Search** finds, as you type:
  - catalog cities (typos and old names such as "Banaras" are fine);
  - the app's **hand-checked places**: verified places (Kinnaur first) and
    passport spots (Varanasi ghats, Jaipur and Agra forts, Kinnaur villages).
    They are found by any of their names ("Recong Peo", "Baby Taj") and
    marked "✓ Verified";
  - places the app has already found nearby;
  - online, anything in India on OpenStreetMap (Photon, with Nominatim on the
    search key when Photon finds nothing).
- **Area pages.** A village, town, valley or district (Kalpa, Kasol, Spiti
  Valley, Kinnaur district) opens a page like a city's: its places within a
  radius set by the kind of place (village 8 km, town 15, city 25, valley
  25, district 40, state 60; the app's own villages 6), the hand-checked
  ones first among equals, each marked "✓ Verified". A single place (a
  temple, a café) still opens its details. Catalog cities open their city
  page as before (35 km).
- **Photos.** Every place card shows a photo: its own, or one found on
  Wikimedia (the place's article, a nearby article with its name, or Commons
  photos taken within 200 m). A photo found for a saved place is stored with
  it. City and area pages have a **Photos** strip of their places (up to 12),
  each opening its place; with no photo found the strip doesn't show. An
  area with no photo of its own uses its first place's, or one taken near
  its centre.
- **More kinds of places** around a city or area: besides viewpoints,
  springs, caves, historic sites, lakes and nature reserves, now temples,
  gurdwaras, mosques and churches with a Wikidata entry, Buddhist
  monasteries (with or without), museums, notable parks and gardens,
  beaches and zoos.

## How it works

| Piece | File |
| --- | --- |
| Search (local, Photon, Nominatim, merge) | `lib/features/explore/data/place_search_service.dart` |
| Area size by kind, area link and page model | `lib/features/explore/domain/area.dart` |
| Hand-checked places, merging with saved ones | `lib/features/explore/domain/curated_places.dart`, `data/curated_places_repository.dart` |
| City and area page, photo strip, card photos | `lib/features/explore/presentation/city_detail_screen.dart` (`/city/:id`, `/area?name&lat&lng&km&state&kind`) |
| Opening a result | `openSearchResult` in `presentation/widgets/explore_search_bar.dart` |
| Search page and its kept query / results | `SearchScreen`, `explore/application/search_session.dart` (test: `test/search_back_navigation_test.dart`) |
| Places fetched around a point (Wikipedia, Overpass) | `lib/features/locations/data/nearby_places_service.dart` |
| Photos and card thumbnails | `lib/features/locations/data/place_photos_service.dart` (`thumbFor`, `placeThumbProvider`) |

- Card photos are looked up two places at a time, and each place once (a
  place with none isn't asked again; a failed lookup is). Thumbnails are
  Wikimedia's standard 330 px, big photos 960 px: Wikimedia refuses other
  widths (HTTP 429).
- Every request sends `appUserAgent` (`lib/core/network/app_user_agent.dart`):
  the app's name and repo link. Wikimedia has refused requests without one
  since August 2025, and photo downloads (`Image.network`) would otherwise
  say only "Dart"; `AppHttpOverrides`, set in `main()`, covers those.
- A saved place and a hand-checked place with the same name within 400 m
  are one place: the hand-checked one is listed and takes the saved one's
  photo.
- Version 1 still hides waterfalls, peaks and treks, cafés and camping
  (`LocationRepository.hiddenCategories`); the new kinds don't include them.
