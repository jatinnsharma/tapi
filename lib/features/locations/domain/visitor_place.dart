// The map also lists places nobody can visit (an army headquarters, a police
// post) and names written only in a script most travellers can't read. Neither
// belongs in a plan or a list of places to see.

/// Army, police and government offices.
final _closedToVisitors = RegExp(
  r'\b(corps|regiment(al)?|battalion|brigade|cantonment board|army|'
  r'air force|military|bsf|itbp|crpf|cisf|ssb|bro camp|police|jail|prison|'
  r'secretariat|collectorate|high court|district court|sessions court|'
  r'headquarters|hq)\b',
  caseSensitive: false,
);

/// Words that make one of those a place to see after all: a war memorial, a
/// regimental museum.
final _forVisitors = RegExp(
  r'\b(museum|memorial|monument|park|garden|bagh|temple|mandir|gurdwara|'
  r'gurudwara|church|cathedral|mosque|masjid|dargah|fort|palace|mahal|lake|'
  r'gompa|monastery|stupa|bazaar|bazar|market|beach|view|point|ghat|tomb|'
  r'gallery|zoo|hall of fame)\b',
  caseSensitive: false,
);

/// Letters most travellers in India can read: Latin or Devanagari.
final _readable = RegExp(r'[A-Za-z\u0900-\u097F]');

/// Whether a visitor can go to [name], and read it.
bool isVisitorPlace(String name) =>
    _readable.hasMatch(name) &&
    (!_closedToVisitors.hasMatch(name) || _forVisitors.hasMatch(name));

/// The best name on an OpenStreetMap place for someone who reads English or
/// Hindi; null when it only has others.
String? readableName(Map<String, String> tags) {
  for (final key in const ['name:en', 'int_name', 'name', 'name:hi']) {
    final name = tags[key]?.trim();
    if (name != null && _readable.hasMatch(name)) return name;
  }
  return null;
}
