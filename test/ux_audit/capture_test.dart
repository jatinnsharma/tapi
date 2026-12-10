// UX audit capture (throwaway branch, not for merging). Renders the real app
// (router, tabs, real data stores) at 360 x 640 in light/dark and text 1.0 /
// 1.3, prints each screen as base64 JPEG to the log, and runs the overflow,
// tap-target, label and contrast checks.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/core/database/database_service.dart';
import 'package:real_world_exploration/core/router/app_router.dart';
import 'package:real_world_exploration/core/services/firebase_status.dart';
import 'package:real_world_exploration/core/services/location_service.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/core/theme/glass.dart';
import 'package:real_world_exploration/features/ai/data/gemini_client.dart';
import 'package:real_world_exploration/features/auth/application/auth_service.dart';
import 'package:real_world_exploration/features/challenges/application/daily_challenge_service.dart';
import 'package:real_world_exploration/features/challenges/application/streak_service.dart';
import 'package:real_world_exploration/features/challenges/domain/streak_data.dart';
import 'package:real_world_exploration/features/explore/data/city_repository.dart';
import 'package:real_world_exploration/features/explore/data/place_search_service.dart';
import 'package:real_world_exploration/features/locations/data/location_repository.dart';
import 'package:real_world_exploration/features/locations/data/nearby_places_service.dart';
import 'package:real_world_exploration/features/locations/data/place_photos_service.dart';
import 'package:real_world_exploration/features/locations/domain/location.dart';
import 'package:real_world_exploration/features/notifications/application/reminder_scheduler.dart';
import 'package:real_world_exploration/features/notifications/domain/reminder_schedule.dart';
import 'package:real_world_exploration/features/onboarding/application/onboarding_service.dart';
import 'package:real_world_exploration/features/passport/application/passport_service.dart';
import 'package:real_world_exploration/features/passport/application/stamp_sound.dart';
import 'package:real_world_exploration/features/passport/data/passport_catalog_repository.dart';
import 'package:real_world_exploration/features/passport/domain/passport_stamp.dart';
import 'package:real_world_exploration/features/places/data/place_catalog_repository.dart';
import 'package:real_world_exploration/features/planner/data/saved_trips_repository.dart';
import 'package:real_world_exploration/features/planner/data/trip_planner_service.dart';
import 'package:real_world_exploration/features/planner/domain/planner_input.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/social/application/friend_challenge_service.dart';
import 'package:real_world_exploration/features/social/data/social_repository.dart';
import 'package:real_world_exploration/features/social/domain/explorer_profile.dart';
import 'package:real_world_exploration/features/tracking/data/adventure_repository.dart';
import 'package:real_world_exploration/features/tracking/data/directions_service.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/data/route_modes_repository.dart';
import 'package:real_world_exploration/features/weather/application/weather_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _chandigarh = LatLng(30.7333, 76.7794);
final _boundary = GlobalKey();

class _Gps extends LocationService {
  @override
  Future<LatLng?> getCurrentLocation({
    bool acceptRecent = false,
    Duration recentFor = const Duration(minutes: 10),
  }) async => _chandigarh;

  @override
  Future<bool> requestPermission() async => true;
}

class _NoLookup implements NearbyPlacesService {
  @override
  Future<int> ensureFresh(LatLng around, {bool force = false}) async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoReminders implements ReminderScheduler {
  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> apply(List<ReminderSpec> specs) async {}
}

class _NoRoutes extends Fake implements DirectionsService {}

class _NoPhotos extends PlacePhotosService {
  _NoPhotos() : super(Dio());

  @override
  Future<String?> thumbFor(PlaceKey place) async => null;

  @override
  Future<List<PlacePhoto>> photosFor(PlaceKey place) async => const [];
}

class _NoSocial extends Fake implements SocialRepository {
  @override
  Future<List<ExplorerProfile>> getAllExplorers({
    required String excludingUid,
  }) async => const [];
}

class _FileAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final bytes = await File(key).readAsBytes();
    return ByteData.sublistView(bytes);
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      File(key).readAsString();
}

ExploreLocation _manali(
  String id,
  String name,
  LocationCategory category,
  double lat,
  double lng,
  String about,
) => ExploreLocation(
  id: id,
  name: name,
  category: category,
  description: about,
  latitude: lat,
  longitude: lng,
  city: 'Manali',
  district: 'Kullu',
  region: 'Himachal Pradesh',
);

/// Fixture places (as if fetched online earlier), so the offline planner
/// makes a real Manali plan.
final _manaliPlaces = [
  _manali('m-hadimba', 'Hadimba Devi Temple', LocationCategory.heritage,
      32.2486, 77.1804, 'A wooden temple in a cedar forest.'),
  _manali('m-manu', 'Manu Temple', LocationCategory.heritage, 32.2602,
      77.1776, 'Temple above Old Manali.'),
  _manali('m-vashisht', 'Vashisht Hot Springs', LocationCategory.nature,
      32.2665, 77.1880, 'Hot water baths by an old temple.'),
  _manali('m-mall', 'Mall Road', LocationCategory.photography, 32.2425,
      77.1887, 'The main market street.'),
  _manali('m-gompa', 'Gadhan Thekchhokling Gompa', LocationCategory.heritage,
      32.2437, 77.1891, 'Tibetan monastery near the bus stand.'),
  _manali('m-vanvihar', 'Van Vihar', LocationCategory.nature, 32.2408,
      77.1875, 'Deodar park by the Beas river.'),
  _manali('m-solang', 'Solang Valley', LocationCategory.viewpoint, 32.3166,
      77.1555, 'Snow slopes and a ropeway.'),
  _manali('m-naggar', 'Naggar Castle', LocationCategory.heritage, 32.1145,
      77.1718, 'Old stone-and-wood castle with valley views.'),
  _manali('m-nehru', 'Nehru Kund', LocationCategory.nature, 32.2933,
      77.1789, 'A cold spring on the Leh road.'),
];

PlaceVisit _visit(String name, double lat, double lng, DateTime at) =>
    PlaceVisit(
      placeId: name,
      name: name,
      latitude: lat,
      longitude: lng,
      reachedAt: at,
      adventureId: 'trip-$name',
    );

final _visits = [
  _visit('Assi Ghat', 25.2900, 83.0060, DateTime(2026, 11, 10, 7)),
  _visit('Dashashwamedh Ghat', 25.3070, 83.0105, DateTime(2026, 11, 10, 18)),
  _visit('Hawa Mahal', 26.9239, 75.8267, DateTime(2026, 10, 2, 9)),
  _visit('Hadimba Devi Temple', 32.2486, 77.1804, DateTime(2026, 6, 1, 11)),
];

late String _freshDir;
late String _tripDir;
late TripPlan _trip;

typedef _Variant = ({String name, ThemeMode mode, double scale});

const List<_Variant> _variants = [
  (name: 'light-1.0', mode: ThemeMode.light, scale: 1.0),
  (name: 'light-1.3', mode: ThemeMode.light, scale: 1.3),
  (name: 'dark-1.0', mode: ThemeMode.dark, scale: 1.0),
  (name: 'dark-1.3', mode: ThemeMode.dark, scale: 1.3),
];

class _App extends ConsumerWidget {
  const _App(this.mode);
  final ThemeMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: mode,
      builder: (context, child) => RepaintBoundary(
        key: _boundary,
        child: AppBackground(child: child ?? const SizedBox.shrink()),
      ),
      routerConfig: router,
    );
  }
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      final file = File(f);
      if (!file.existsSync()) {
        // ignore: avoid_print
        print('FONT_MISSING $f');
        continue;
      }
      final bytes = file.readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await load('Inter', [
    for (final w in [400, 500, 600, 700]) 'assets/fonts/Inter-$w.ttf',
  ]);
  await load('NotoSansDevanagari', [
    'assets/fonts/NotoSansDevanagari-400.ttf',
    'assets/fonts/NotoSansDevanagari-600.ttf',
  ]);
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  if (dir.existsSync()) {
    final icons = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('MaterialIcons'))
        .map((f) => f.path)
        .toList();
    await load('MaterialIcons', icons);
    final roboto = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('Roboto-'))
        .map((f) => f.path)
        .toList();
    if (roboto.isNotEmpty) await load('Roboto', roboto);
  } else {
    // ignore: avoid_print
    print('FONT_MISSING material_fonts in "$root"');
  }
}

List<Override> _overrides({bool onboarded = true, bool stamps = false}) => [
  firebaseReadyProvider.overrideWithValue(true),
  authStateProvider.overrideWith((ref) => Stream.value(null)),
  socialRepositoryProvider.overrideWithValue(_NoSocial()),
  friendChallengesProvider.overrideWith((ref) => Stream.value(const [])),
  onboardingCompletedProvider.overrideWith(
    () => OnboardingNotifier(initial: onboarded),
  ),
  locationServiceProvider.overrideWithValue(_Gps()),
  nearbyPlacesServiceProvider.overrideWithValue(_NoLookup()),
  currentWeatherProvider.overrideWith((ref) async => null),
  weatherAdvisoryProvider.overrideWith((ref, at) async => null),
  streakDataProvider.overrideWith(
    (ref) async => const StreakData(
      currentStreak: 0,
      bestStreak: 0,
      completedToday: false,
      freezesAvailable: 0,
    ),
  ),
  todayChallengeProgressProvider.overrideWith(
    (ref) => Future.error(StateError('none')),
  ),
  placePhotosServiceProvider.overrideWithValue(_NoPhotos()),
  directionsServiceProvider.overrideWithValue(_NoRoutes()),
  stampSoundProvider.overrideWithValue(const SilentStampSound()),
  reminderSchedulerProvider.overrideWithValue(_NoReminders()),
  cityRepositoryProvider.overrideWithValue(
    CityRepository(bundle: _FileAssetBundle()),
  ),
  if (stamps)
    passportStampsProvider.overrideWith((ref) async {
      final cities = await ref.watch(cityRepositoryProvider).getCities();
      final catalog = await ref.watch(passportCatalogProvider.future);
      return buildStamps(_visits, cities, catalog: catalog);
    }),
];

// ignore: avoid_print
void _log(String line) => print(line);

Future<void> _settle(WidgetTester tester, {int rounds = 8}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Scrolls the page's main vertical list until [finder] is built and shown.
Future<bool> _scrollTo(WidgetTester tester, Finder finder) async {
  final lists = find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
  );
  if (lists.evaluate().isEmpty) return false;
  try {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: lists.first,
      maxScrolls: 40,
    );
    await tester.pump();
    return true;
  } catch (e) {
    _log('SCROLL_MISS $e'.split('\n').first);
    return false;
  }
}

Future<void> _shot(
  WidgetTester tester,
  String name, {
  double ratio = 1.0,
}) async {
  final finder = find.byKey(_boundary);
  if (finder.evaluate().isEmpty) {
    _log('CAPTURE_FAIL $name no boundary');
    return;
  }
  final ro = tester.renderObject<RenderRepaintBoundary>(finder);
  await tester.runAsync(() async {
    try {
      final image = await ro.toImage(pixelRatio: ratio);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final decoded = img.decodePng(data!.buffer.asUint8List())!;
      final jpg = img.encodeJpg(decoded, quality: 70);
      final b64 = base64Encode(jpg);
      _log('CAPTURE_BEGIN $name ${decoded.width}x${decoded.height}');
      for (var i = 0; i < b64.length; i += 3000) {
        _log('CAPTURE:${b64.substring(i, math.min(i + 3000, b64.length))}');
      }
      _log('CAPTURE_END $name');
    } catch (e) {
      _log('CAPTURE_FAIL $name $e');
    }
  });
}

Future<void> _a11y(WidgetTester tester, String name, {bool all = true}) async {
  final handle = tester.ensureSemantics();
  await tester.pump();
  final guidelines = <(String, AccessibilityGuideline)>[
    if (all) ('tap48', androidTapTargetGuideline),
    if (all) ('labels', labeledTapTargetGuideline),
    ('contrast', textContrastGuideline),
  ];
  for (final (label, g) in guidelines) {
    try {
      final e = await g.evaluate(tester);
      _log('A11Y $name $label ${e.passed ? 'PASS' : 'FAIL'}');
      if (!e.passed) {
        for (final l in (e.reason ?? '').split('\n').where((l) => l.trim().isNotEmpty).take(14)) {
          _log('A11Y_REASON $name $label $l');
        }
      }
    } catch (err) {
      _log('A11Y $name $label ERROR ${'$err'.split('\n').first}');
    }
  }
  handle.dispose();
}

/// Errors reported while rendering (overflows, failed builds), by line.
final _errors = <String>[];

void _flushErrors(String name) {
  for (final e in _errors.toSet()) {
    _log('ERR $name $e');
  }
  _errors.clear();
}

String _describe(FlutterErrorDetails d) {
  final first = d.exceptionAsString().split('\n').first;
  final text = d.toString();
  final where = RegExp(r'(lib/[\w/]+\.dart):(\d+)').allMatches(text).map(
    (m) => '${m.group(1)}:${m.group(2)}',
  );
  return '$first @ ${where.take(2).join(' ')}';
}

/// One screen: set up, then every variant, then the checks.
Future<void> _screen(
  WidgetTester tester,
  String name, {
  required Future<void> Function(GoRouterLike go) open,
  bool fresh = false,
  bool onboarded = true,
  bool stamps = false,
  bool tall = false,
  Future<void> Function(WidgetTester tester)? after,
}) async {
  final oldOnError = FlutterError.onError;
  FlutterError.onError = (d) => _errors.add(_describe(d));
  try {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(
      () => databaseFactoryFfi.setDatabasesPath(fresh ? _freshDir : _tripDir),
    );
    final container = ProviderContainer(
      overrides: _overrides(onboarded: onboarded, stamps: stamps),
    );
    addTearDown(container.dispose);
    Future<void> pumpApp(ThemeMode mode) => tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: _App(mode)),
    );
    await pumpApp(ThemeMode.light);
    await _settle(tester);
    final router = container.read(appRouterProvider);
    await open(GoRouterLike(router));
    await _settle(tester, rounds: 16);
    if (after != null) {
      await after(tester);
      await _settle(tester);
    }
    _flushErrors('$name setup');

    for (final v in _variants) {
      tester.platformDispatcher.textScaleFactorTestValue = v.scale;
      await pumpApp(v.mode);
      await _settle(tester, rounds: 4);
      await _shot(
        tester,
        '$name.${v.name}',
        ratio: v.name == 'light-1.0' ? 1.5 : 1.0,
      );
      _flushErrors('$name.${v.name}');
      if (v.name == 'light-1.0') await _a11y(tester, '$name.light');
      if (v.name == 'dark-1.0') await _a11y(tester, '$name.dark', all: false);
    }
    tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    if (tall) {
      await pumpApp(ThemeMode.light);
      tester.view.physicalSize = const Size(360, 2200);
      await _settle(tester, rounds: 4);
      await _shot(tester, '$name.tall', ratio: 1.0);
      _flushErrors('$name.tall');
    }
  } catch (e, s) {
    _log('SCREEN_FAIL $name $e ${s.toString().split('\n').take(4).join(' | ')}');
  } finally {
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.reset();
    FlutterError.onError = oldOnError;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  }
}

/// go / push without awaiting the push result.
class GoRouterLike {
  GoRouterLike(this.router);
  final dynamic router;
  void go(String location) => router.go(location);
  void push(String location) {
    router.push(location);
  }
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  if (f.evaluate().isEmpty) await _scrollTo(tester, f);
  if (f.evaluate().isEmpty) {
    _log('TAP_MISS "$text"');
    return;
  }
  await tester.ensureVisible(f.first);
  await tester.pump();
  await tester.tap(f.first, warnIfMissed: false);
}

final _stopRows = find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('stop-'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadFonts();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    _freshDir = Directory.systemTemp.createTempSync('ux_fresh').path;
    _tripDir = Directory.systemTemp.createTempSync('ux_trip').path;

    // The trip store: Manali places (as if fetched online), then a plan
    // made by the real offline planner, saved like the planner screen does.
    await databaseFactoryFfi.setDatabasesPath(_tripDir);
    final db = DatabaseService();
    final locations = LocationRepository(db);
    await locations.insertMany(_manaliPlaces);
    final bundle = _FileAssetBundle();
    final dio = Dio();
    final cities = CityRepository(bundle: bundle);
    final service = TripPlannerService(
      geminiClient: GeminiClient(dio),
      nearbyPlacesService: NearbyPlacesService(dio, locations),
      locationRepository: locations,
      cityRepository: cities,
      placeSearchService: PlaceSearchService(dio: dio, cityRepository: cities),
      isAiReady: false,
      transitRepository: TransitRepository(bundle: bundle),
      placeCatalogRepository: PlaceCatalogRepository(bundle: bundle),
    );
    _trip = await service.generatePlan(
      PlannerInput(
        destination: 'Manali',
        cityId: 'manali',
        daysCount: 3,
        travelingFrom: 'Chandigarh',
        startDate: DateTime(2027, 1, 22),
        companion: TripCompanion.friends,
        budget: TripBudget.budget,
        travellers: 3,
        interests: const ['Nature & Views', 'Cafes'],
      ),
    );
    await SavedTripsRepository(db).saveTrip(_trip);
    _log('TRIP ${_trip.id} ${_trip.title} days=${_trip.days.length} '
        'stops=${_trip.days.map((d) => d.stops.length).join('/')} '
        'there=${_trip.gettingThere.map((l) => '${l.mode.name} ${l.departs}').join(', ')} '
        'back=${_trip.returnJourney.map((l) => '${l.mode.name} ${l.departs}').join(', ')} '
        'left=${_trip.notInPlan.length}');
    for (final d in _trip.days) {
      _log('DAY ${d.dayNumber} ${d.title} | ${d.stops.map((s) => '${s.timeSlot}:${s.placeName}').join(' ; ')} | tip=${d.dayTip}');
    }
  });

  testWidgets('onboarding', skip: true, (t) => _screen(
    t,
    'onboarding',
    fresh: true,
    onboarded: false,
    open: (r) async {},
  ));

  testWidgets('home-new', skip: true, (t) => _screen(
    t,
    'home-new',
    fresh: true,
    tall: true,
    open: (r) async => r.go('/explore'),
  ));

  testWidgets('home-trip', skip: true, (t) => _screen(
    t,
    'home-trip',
    tall: true,
    open: (r) async => r.go('/explore'),
  ));

  testWidgets('search-banaras', skip: true, (t) => _screen(
    t,
    'search-banaras',
    open: (r) async {
      r.go('/explore');
      r.push('/search');
    },
    after: (tester) async {
      final field = find.byType(TextField);
      if (field.evaluate().isEmpty) {
        _log('TAP_MISS search field');
        return;
      }
      await tester.enterText(field.first, 'Banaras');
      await _settle(tester, rounds: 25);
    },
  ));

  testWidgets('city-manali', (t) => _screen(
    t,
    'city-manali',
    tall: true,
    open: (r) async {
      r.go('/explore');
      r.push('/city/manali');
    },
  ));

  testWidgets('planner-form', skip: true, (t) => _screen(
    t,
    'planner-form',
    tall: true,
    open: (r) async {
      r.go('/explore');
      r.push('/trip-planner?destination=Manali&cityId=manali');
    },
  ));

  testWidgets('planner-tailor', skip: true, (t) => _screen(
    t,
    'planner-tailor',
    tall: true,
    open: (r) async {
      r.go('/explore');
      r.push('/trip-planner?destination=Manali&cityId=manali');
    },
    after: (tester) => _tapText(tester, 'Tailor it'),
  ));

  testWidgets('trips', skip: true, (t) => _screen(
    t,
    'trips',
    open: (r) async => r.go('/trips'),
  ));

  testWidgets('trip-plan', skip: true, (t) => _screen(
    t,
    'trip-plan',
    tall: true,
    open: (r) async {
      r.go('/trips');
      r.push('/trips/${_trip.id}');
    },
  ));

  testWidgets('trip-plan-day2', skip: true, (t) => _screen(
    t,
    'trip-plan-day2',
    tall: true,
    open: (r) async {
      r.go('/trips');
      r.push('/trips/${_trip.id}?day=2');
    },
  ));

  testWidgets('trip-stop-sheet', skip: true, (t) => _screen(
    t,
    'trip-stop-sheet',
    open: (r) async {
      r.go('/trips');
      r.push('/trips/${_trip.id}');
    },
    after: (tester) async {
      await _scrollTo(tester, _stopRows.first);
      if (_stopRows.evaluate().isEmpty) {
        _log('TAP_MISS stop row');
        return;
      }
      await tester.tap(_stopRows.first, warnIfMissed: false);
    },
  ));

  testWidgets('trip-more', skip: true, (t) => _screen(
    t,
    'trip-more',
    open: (r) async {
      r.go('/trips');
      r.push('/trips/${_trip.id}');
    },
    after: (tester) async {
      final more = find.byTooltip('More');
      if (more.evaluate().isEmpty) {
        _log('TAP_MISS More');
        return;
      }
      await tester.tap(more.first, warnIfMissed: false);
    },
  ));

  testWidgets('trip-essentials', skip: true, (t) => _screen(
    t,
    'trip-essentials',
    tall: true,
    open: (r) async {
      r.go('/trips');
      r.push('/trips/${_trip.id}');
    },
    after: (tester) => _tapText(tester, 'Essentials'),
  ));

  testWidgets('map', skip: true, (t) => _screen(
    t,
    'map',
    open: (r) async => r.go('/map'),
  ));

  testWidgets('friends', skip: true, (t) => _screen(
    t,
    'friends',
    tall: true,
    open: (r) async => r.go('/social'),
  ));

  testWidgets('you', (t) => _screen(
    t,
    'you',
    stamps: true,
    tall: true,
    open: (r) async => r.go('/passport'),
  ));

  testWidgets('passport-book', (t) => _screen(
    t,
    'passport-book',
    stamps: true,
    open: (r) async {
      r.go('/passport');
      r.push('/passport-stamps');
    },
  ));

  testWidgets('safety', skip: true, (t) => _screen(
    t,
    'safety',
    tall: true,
    open: (r) async {
      r.go('/explore');
      r.push('/safety');
    },
  ));

  testWidgets('settings', skip: true, (t) => _screen(
    t,
    'settings',
    tall: true,
    open: (r) async {
      r.go('/passport');
      r.push('/settings');
    },
  ));

  testWidgets('wishlist', skip: true, (t) => _screen(
    t,
    'wishlist',
    open: (r) async {
      r.go('/explore');
      r.push('/wishlist');
    },
  ));

  testWidgets('preferences', skip: true, (t) => _screen(
    t,
    'preferences',
    tall: true,
    open: (r) async {
      r.go('/explore');
      r.push('/preferences');
    },
  ));

  testWidgets('trip-share', skip: true, (t) => _screen(
    t,
    'trip-share',
    open: (r) async {
      r.go('/trips');
      r.push('/trips/${_trip.id}');
    },
    after: (tester) async {
      final share = find.byTooltip('Share trip');
      if (share.evaluate().isEmpty) {
        _log('TAP_MISS Share trip');
        return;
      }
      await tester.tap(share.first, warnIfMissed: false);
    },
  ));

  testWidgets('trip-day2-emergency', skip: true, (t) => _screen(
    t,
    'trip-day2-emergency',
    open: (r) async {
      r.go('/trips');
      r.push('/trips/${_trip.id}?day=1');
    },
    after: (tester) => _tapText(tester, 'Emergency nearby'),
  ));

  testWidgets('trip-not-in-plan', skip: true, (t) => _screen(
    t,
    'trip-not-in-plan',
    tall: true,
    open: (r) async {
      r.go('/trips');
      r.push('/trips/${_trip.id}');
    },
    after: (tester) => _tapText(tester, 'Not in this plan (5)'),
  ));

  testWidgets('essentials-budget', skip: true, (t) => _screen(
    t,
    'essentials-budget',
    open: (r) async {
      r.go('/trips');
      r.push('/trips/${_trip.id}');
    },
    after: (tester) async {
      await _tapText(tester, 'Essentials');
      await _settle(tester, rounds: 10);
      await _scrollTo(tester, find.text('Total'));
    },
  ));

  testWidgets('debug-providers', skip: true, (tester) async {
    await tester.runAsync(() => databaseFactoryFfi.setDatabasesPath(_tripDir));
    final container = ProviderContainer(overrides: _overrides(stamps: true));
    addTearDown(container.dispose);
    Future<void> probe(String name, Future<Object?> Function() f) async {
      final sw = Stopwatch()..start();
      await tester.runAsync(() async {
        try {
          final v = await f().timeout(const Duration(seconds: 20));
          _log('PROBE $name OK ${sw.elapsedMilliseconds}ms ${'$v'.split('\n').first}');
        } catch (e, s) {
          _log('PROBE $name ERROR ${sw.elapsedMilliseconds}ms $e ${s.toString().split('\n').take(3).join(' | ')}');
        }
      });
    }

    await probe('city', () => container.read(cityRepositoryProvider).getCityById('manali'));
    await probe('routeModes', () => container.read(routeModesCatalogProvider.future));
    await probe('transit', () => container.read(transitIndexProvider.future));
    await probe('modes', () async {
      final m = await container.read(
        travelModesProvider((
          from: 'Chandigarh',
          to: 'manali',
          day: _trip.startDate,
          budget: TripBudget.budget,
        )).future,
      );
      return m == null ? 'null' : '${m.modes} ${m.why} ${m.options.length} options';
    });
    await probe('stamps', () async {
      final st = await container.read(passportStampsProvider.future);
      return '${st.length} stamps';
    });
  });

  testWidgets('city-place-sheet', (t) => _screen(
    t,
    'city-place-sheet',
    open: (r) async {
      r.go('/explore');
      r.push('/city/manali');
    },
    after: (tester) => _tapText(tester, 'Hadimba Devi Temple'),
  ));
}
