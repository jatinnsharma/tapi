import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/ecosystem/presentation/transport_screen.dart';
import 'package:real_world_exploration/features/explore/data/place_search_service.dart';
import 'package:real_world_exploration/features/explore/domain/search_result.dart';
import 'package:real_world_exploration/features/transit/data/nearby_hubs_service.dart';
import 'package:real_world_exploration/features/transit/data/transit_repository.dart';
import 'package:real_world_exploration/features/transit/domain/nearby_hubs.dart';
import 'package:real_world_exploration/features/transit/domain/transit_index.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _majuli = SearchResult(
  title: 'Majuli',
  subtitle: 'Assam',
  location: LatLng(26.95, 94.17),
  type: SearchResultType.place,
  areaKm: 25,
);

/// The app's own timetable.
final _index = TransitIndex.fromJson(
  jsonDecode(File('assets/data/transit_india.json').readAsStringSync())
      as Map<String, dynamic>,
);

void main() {
  Future<void> open(WidgetTester tester, {String? from, String? to}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          transitIndexProvider.overrideWith((ref) async => _index),
          namedTownProvider.overrideWith(
            (ref, name) async => name == 'Majuli' ? _majuli : null,
          ),
          nearbyHubsProvider.overrideWith(
            (ref, q) => Stream.value([
              const NearbyHub(
                type: HubType.ferry,
                name: 'Kamalabari Ghat',
                latitude: 26.93,
                longitude: 94.16,
                straightKm: 3,
              ),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: TransportScreen(initialFromId: from, initialToId: to),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String place) async {
    await tester.enterText(find.byKey(const ValueKey('any-place-to')), place);
    await tester.tap(find.text('Show ways to travel'));
    await tester.pumpAndSettle();
  }

  testWidgets('any place in India comes first, and stays when scrolled away', (
    tester,
  ) async {
    await open(tester);
    expect(
      tester.getTopLeft(find.text('Anywhere in India')).dy,
      lessThan(tester.getTopLeft(find.text('Bus timetables')).dy),
    );

    await search(tester, 'Majuli');
    expect(find.text('Majuli · Assam'), findsOneWidget);
    expect(find.textContaining('Kamalabari Ghat'), findsWidgets);

    final list = find.byType(Scrollable).first;
    await tester.drag(list, const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kamalabari Ghat'), findsWidgets);
  });

  testWidgets('a place nobody knows is said, not guessed', (tester) async {
    await open(tester);
    await search(tester, 'Zzyzx');
    expect(find.textContaining('Couldn\'t find "Zzyzx"'), findsOneWidget);
  });

  testWidgets('from a bus on Home, that route\'s times come first', (
    tester,
  ) async {
    await open(tester, from: 'chitkul', to: 'chandigarh-isbt-43');
    expect(find.text('Bus timetables'), findsOneWidget);
    // The direct bus first, above journeys with changes.
    final direct = find.textContaining('3:30 PM →');
    expect(direct, findsWidgets);
    expect(
      tester.getTopLeft(direct.first).dy,
      lessThan(tester.getTopLeft(find.textContaining('change').first).dy),
    );
    expect(find.text('Anywhere in India'), findsNothing);
  });

  testWidgets('a link to a stop the timetable does not have still opens', (
    tester,
  ) async {
    await open(tester, from: 'Chandigarh', to: 'gone-stop');
    expect(tester.takeException(), isNull);
    // Found by its name; the unknown one is left to choose.
    expect(find.textContaining('Chandigarh'), findsWidgets);
    expect(find.text('Pick where from and where to.'), findsOneWidget);
  });
}
