import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/router/app_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Screens hidden in this release (see FeatureFlags): only hidden entry
/// points link to them.
const _hidden = [
  '/ecosystem',
  '/groups',
  '/group-adventures',
  '/achievements',
  '/leaderboard',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every link in the app opens a screen that exists', () {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);

    // Paths in context.go('/x'), push('/x') and Uri(path: '/x').
    final link = RegExp(
      r"(?:\.(?:go|push|replace|pushReplacement)(?:<[^>]*>)?\(|Uri\(\s*path:)"
      r"\s*'(/[^']*)'",
    );
    final found = <String, String>{};
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      for (final m in link.allMatches(file.readAsStringSync())) {
        final path = m[1]!.replaceAll(RegExp(r'\$\{[^}]*\}|\$\w+'), 'x');
        if (_hidden.any((h) => path == h || path.startsWith('$h/'))) continue;
        found[path] = file.path;
      }
    }
    expect(found.keys, contains('/getting-around'));
    expect(found.length, greaterThan(20));
    expect(
      router.configuration.findMatch(Uri.parse('/nowhere')).isError,
      isTrue,
    );

    final broken = [
      for (final MapEntry(key: path, value: file) in found.entries)
        if (router.configuration.findMatch(Uri.parse(path)).isError)
          '$path ($file)',
    ];
    expect(broken, isEmpty);
  });
}
