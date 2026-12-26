import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_components.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/components.dart';
import '../../../core/theme/scenery.dart';
import '../../explore/data/city_repository.dart';
import '../../explore/domain/city.dart';
import '../application/onboarding_service.dart';

/// The cities whose pictures stand on the pages, by id. Empty until loaded,
/// when the pages show the drawn hills.
final _picturesProvider = FutureProvider.autoDispose<Map<String, City>>((
  ref,
) async {
  final cities = await ref.watch(cityRepositoryProvider).getCities();
  return {
    for (final c in cities)
      if (_pages.any((p) => p.cityId == c.id)) c.id: c,
  };
});

typedef _Point = ({
  IconData icon,
  FeatureTint feature,
  String title,
  String line,
});

class _Page {
  const _Page({
    required this.cityId,
    required this.title,
    required this.line,
    required this.points,
  });

  final String cityId;
  final String title;
  final String line;
  final List<_Point> points;
}

/// What the app does, in the order a trip needs it. The last page is about
/// location, so the phone's own question comes as no surprise.
final _pages = [
  const _Page(
    cityId: 'leh',
    title: 'Welcome to Tabi',
    line: 'Plan trips across India, get there and remember them.',
    points: [
      (
        icon: Icons.route_rounded,
        feature: FeatureTint.plan,
        title: 'A plan for every day',
        line: 'With timings, the cost and where to stay',
      ),
      (
        icon: Icons.directions_bus_filled_outlined,
        feature: FeatureTint.travel,
        title: 'How to get there and back',
        line: 'Buses, trains, flights and taxis',
      ),
      (
        icon: Icons.approval_outlined,
        feature: FeatureTint.passport,
        title: 'A passport of your own',
        line: 'A stamp for every city, with your photos',
      ),
    ],
  ),
  const _Page(
    cityId: 'jaipur',
    title: 'Plan in four small steps',
    line: 'Answer as much or as little as you want.',
    points: [
      (
        icon: Icons.place_outlined,
        feature: FeatureTint.explore,
        title: 'Where and when',
        line: 'Anywhere in India, on your dates or days off',
      ),
      (
        icon: Icons.group_add_outlined,
        feature: FeatureTint.passport,
        title: 'Who\'s going',
        line: 'Friends in other cities? See where to meet',
      ),
      (
        icon: Icons.favorite_outline_rounded,
        feature: FeatureTint.memories,
        title: 'What you like',
        line: 'Your pace, budget, food and must-see places',
      ),
    ],
  ),
  const _Page(
    cityId: 'manali',
    title: 'Reach without surprises',
    line: 'Only what runs on the day you travel.',
    points: [
      (
        icon: Icons.schedule_rounded,
        feature: FeatureTint.time,
        title: 'Times and fares',
        line: 'Wherever they are known, before you leave home',
      ),
      (
        icon: Icons.ac_unit_rounded,
        feature: FeatureTint.travel,
        title: 'Snow and closed roads',
        line: 'You hear about them before you book',
      ),
      (
        icon: Icons.transfer_within_a_station_rounded,
        feature: FeatureTint.map,
        title: 'Where to get on and off',
        line: 'So you don\'t pay for a taxi you don\'t need',
      ),
    ],
  ),
  if (FeatureFlags.xp)
    const _Page(
      cityId: 'jaipur',
      title: 'How XP works',
      line: 'Earned by walking to real places.',
      points: [
        (
          icon: Icons.camera_alt_outlined,
          feature: FeatureTint.explore,
          title: 'Check in with a photo',
          line: 'Taken there, to level up your rank and collect badges',
        ),
      ],
    ),
  const _Page(
    cityId: 'varanasi',
    title: 'See what\'s around you',
    line: 'Tabi asks for your location for three things.',
    points: [
      (
        icon: Icons.near_me_outlined,
        feature: FeatureTint.travel,
        title: 'Places and stands near you',
        line: 'And the way to them',
      ),
      (
        icon: Icons.directions_walk_rounded,
        feature: FeatureTint.map,
        title: 'Your walks and stamps',
        line: 'Recorded when you start exploring',
      ),
      (
        icon: Icons.lock_outline_rounded,
        feature: FeatureTint.passport,
        title: 'Private to you',
        line: 'Your routes stay on this phone unless you share them',
      ),
    ],
  ),
];

/// The first run: what the app is for, page by page, then location.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  bool _finishing = false;

  /// Ends onboarding. Location is asked only when the user finished the
  /// explanation ([askLocation]); "Skip" and "Not now" don't spring the
  /// system prompt on them (the app asks again when it needs it).
  /// A second tap while finishing is ignored, and a failed permission
  /// request never leaves the user stuck here.
  Future<void> _finishOnboarding({bool askLocation = true}) async {
    if (_finishing) return;
    setState(() => _finishing = true);
    await ref.read(onboardingCompletedProvider.notifier).completeOnboarding();
    if (askLocation) {
      try {
        await ref.read(locationServiceProvider).requestPermission();
      } catch (_) {
        // The app asks again where it needs location.
      }
    }
    if (mounted) context.go('/explore');
  }

  void _nextPage() {
    if (_currentPage < _pages.length - 1) {
      _pageController.nextPage(
        duration: AppMotion.slow,
        curve: AppMotion.curve,
      );
    } else {
      _finishOnboarding();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final last = _currentPage == _pages.length - 1;
    final pictures = ref.watch(_picturesProvider).value ?? const {};
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              itemCount: _pages.length,
              onPageChanged: (index) => setState(() => _currentPage = index),
              itemBuilder: (context, index) => _PageView(
                page: _pages[index],
                picture: pictures[_pages[index].cityId],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
              child: Column(
                children: [
                  Semantics(
                    label: 'Page ${_currentPage + 1} of ${_pages.length}',
                    excludeSemantics: true,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(
                        _pages.length,
                        (index) => AnimatedContainer(
                          duration: AppMotion.base,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          width: _currentPage == index ? 24 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: _currentPage == index
                                ? Theme.of(context).colorScheme.primary
                                : colors.border,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    label: last ? 'Turn on location' : 'Continue',
                    expand: true,
                    loading: _finishing,
                    onPressed: _nextPage,
                  ),
                  AppButton.tertiary(
                    label: last ? 'Not now' : 'Skip',
                    onPressed: _finishing
                        ? null
                        : () => _finishOnboarding(askLocation: false),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One page: a picture of India, what the page is about, and its points.
/// Scrolls on small phones with large text.
class _PageView extends StatelessWidget {
  const _PageView({required this.page, required this.picture});

  final _Page page;
  final City? picture;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: (box.maxHeight * 0.42).clamp(160, 380),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(AppRadius.lg),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AppPhoto(picture?.imageUrl),
                    const PhotoScrim(),
                    if (picture case final city?)
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 14,
                        child: Text(
                          [
                            city.name,
                            if (city.photoBy case final by?) 'Photo: $by',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: Colors.white),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(page.title, style: text.headlineLarge),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    page.line,
                    style: text.bodyLarge?.copyWith(
                      color: AppColors.of(context).textSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  for (final point in page.points)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Row(
                        children: [
                          FeatureIcon(
                            icon: point.icon,
                            feature: point.feature,
                            size: 44,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(point.title, style: text.titleSmall),
                                MutedText(point.line),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
