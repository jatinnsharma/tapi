import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/theme/app_theme.dart';
import 'package:real_world_exploration/features/planner/domain/trip_extras.dart';
import 'package:real_world_exploration/features/planner/domain/trip_leg.dart';
import 'package:real_world_exploration/features/planner/domain/trip_plan.dart';
import 'package:real_world_exploration/features/planner/domain/trip_summary.dart';
import 'package:real_world_exploration/features/planner/presentation/trip_share.dart';
import 'package:real_world_exploration/features/planner/presentation/trip_summary_line.dart';

TripPlan _plan({
  int days = 3,
  DateTime? start,
  List<TripLeg> there = const [],
  List<TripLeg> back = const [],
  String? language,
}) => TripPlan(
  id: 't',
  title: 'Trip',
  destination: 'Manali',
  daysCount: days,
  startDate: start,
  createdAt: DateTime(2026, 12, 1),
  days: [
    for (var i = 1; i <= days; i++)
      TripDayPlan(dayNumber: i, title: 'Day $i', stops: const []),
  ],
  gettingThere: there,
  returnJourney: back,
  language: language,
);

const _volvoThere = TripLeg(
  mode: TripLegMode.bus,
  departs: '21:15',
  durationMinutes: 720,
  operator: 'HRTC',
  serviceName: 'Volvo',
  boardingPoint: 'ISBT 43',
);
const _volvoBack = TripLeg(
  mode: TripLegMode.bus,
  departs: '18:00',
  durationMinutes: 750,
  operator: 'HRTC',
  serviceName: 'Volvo',
);

void main() {
  test('overnight there and back: leave the evening before Day 1', () {
    // Day 1 is Saturday 19 December 2026.
    final s = tripSummaryFor(
      _plan(
        start: DateTime(2026, 12, 19),
        there: const [_volvoThere],
        back: const [_volvoBack],
      ),
    );
    expect(s.nights, 2);
    expect(s.travelNights, 2);
    expect(
      s.line(),
      '3 days · 2 nights (+2 on the bus) · '
      'Leave Fri 9:15 PM (HRTC Volvo from ISBT 43) · Back Tue 6:30 AM',
    );    // The trip screen's line is short; Getting there has the details.
    expect(
      s.line('en', true),
      '3 days · 2 nights (+2 on the bus) · Leave Fri 9:15 PM · Back Tue 6:30 AM',
    );
  });

  test('hotel nights match the budget', () {
    for (final days in [1, 2, 3, 5]) {
      final plan = _plan(days: days, there: const [_volvoThere]);
      expect(tripSummaryFor(plan).nights, estimateBudget(plan).nights);
    }
  });

  test('a day train: same day, no night on the way', () {
    final s = tripSummaryFor(
      _plan(
        days: 1,
        start: DateTime(2026, 12, 11),
        there: const [
          TripLeg(
            mode: TripLegMode.train,
            departs: '06:00',
            durationMinutes: 110,
            operator: 'IRCTC',
            serviceName: '12002 Bhopal Shatabdi',
            from: 'New Delhi station',
          ),
        ],
      ),
    );
    expect(s.travelNights, 0);
    expect(
      s.line(),
      '1 day · 0 nights · Leave Fri 6:00 AM '
      '(IRCTC 12002 Bhopal Shatabdi from New Delhi station)',
    );
  });

  test('a bus then a shuttle: arrival counts the second leg', () {
    final span = journeySpan(const [
      TripLeg(mode: TripLegMode.bus, departs: '17:50', durationMinutes: 765),
      TripLeg(
        mode: TripLegMode.sharedJeep,
        departs: '07:00',
        durationMinutes: 30,
      ),
    ]);
    expect(span!.departs, 17 * 60 + 50);
    expect(span.arrives, 1440 + 7 * 60 + 30);
  });

  test('no journey yet: ask how they will travel, in their language', () {
    expect(tripSummaryFor(_plan()).hasJourney, isFalse);
    expect(
      tripSummaryFor(_plan()).line(),
      "3 days · 2 nights · Choose how you'll travel",
    );
    expect(
      tripSummaryFor(_plan(language: 'hinglish')).line('hinglish'),
      '3 din · 2 raat · Kaise jaoge, chuno',
    );
    expect(tripSummaryFor(_plan()).line('hi'), contains('दिन'));
  });

  test('the shared text carries the summary', () {
    final text = tripAsText(
      _plan(start: DateTime(2026, 12, 19), there: const [_volvoThere]),
    );
    expect(text, contains('Leave Fri 9:15 PM'));
  });

  testWidgets('the header line links to Getting there without a journey', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: TripSummaryLine(
            plan: _plan(),
            onChooseTravel: () => opened = true,
          ),
        ),
      ),
    );
    await tester.tap(find.text("Choose how you'll travel"));
    expect(opened, isTrue);
  });
}
