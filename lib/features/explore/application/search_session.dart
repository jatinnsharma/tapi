import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/search_result.dart';

/// What the Search page last showed: the query and its results. Kept while
/// the app runs, so coming back to Search (from a place, a city page or a
/// plan) shows the same search, not an empty box.
class SearchSession {
  const SearchSession({
    this.query = '',
    this.local = const [],
    this.online = const [],
    this.onlineUnavailable = false,
    this.searchedEverywhere = false,
  });

  final String query;

  /// Results found on the phone.
  final List<SearchResult> local;

  /// Results found online.
  final List<SearchResult> online;
  final bool onlineUnavailable;
  final bool searchedEverywhere;

  static const empty = SearchSession();
}

final searchSessionProvider =
    NotifierProvider<SearchSessionNotifier, SearchSession>(
      SearchSessionNotifier.new,
    );

class SearchSessionNotifier extends Notifier<SearchSession> {
  @override
  SearchSession build() => SearchSession.empty;

  void remember(SearchSession session) => state = session;

  void clear() => state = SearchSession.empty;
}
