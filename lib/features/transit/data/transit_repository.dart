import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/transit_index.dart';

final transitRepositoryProvider = Provider<TransitRepository>((ref) {
  return TransitRepository();
});

/// The bundled timetable, loaded once. Empty if it can't be read, so the
/// rest of the app just shows no bus data.
final transitIndexProvider = FutureProvider<TransitIndex>((ref) {
  return ref.watch(transitRepositoryProvider).load();
});

/// Bus timetables bundled with the app (works offline, where they're most
/// needed). Starts with Kinnaur: Chandigarh and Shimla to Reckong Peo, and
/// the local buses to Kalpa, Sangla and Chitkul.
class TransitRepository {
  TransitRepository({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const assetPath = 'assets/data/transit_india.json';

  final AssetBundle _bundle;
  Future<TransitIndex>? _loading;

  Future<TransitIndex> load() => _loading ??= _read();

  Future<TransitIndex> _read() async {
    try {
      final raw = await _bundle.loadString(assetPath);
      return TransitIndex.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return TransitIndex.empty();
    }
  }
}
