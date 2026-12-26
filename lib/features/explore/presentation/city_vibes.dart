import 'package:flutter/material.dart';

typedef CityVibe = ({String label, IconData icon, Set<String> categories});

/// The vibes a user can browse places by, and the city kinds behind each.
const List<CityVibe> cityVibes = [
  (label: 'Hills', icon: Icons.landscape_rounded, categories: {'hill_station'}),
  (
    label: 'Heritage',
    icon: Icons.account_balance_rounded,
    categories: {'heritage'},
  ),
  (label: 'Nature', icon: Icons.forest_rounded, categories: {'nature'}),
  (
    label: 'Spiritual',
    icon: Icons.temple_hindu_rounded,
    categories: {'spiritual'},
  ),
  (
    label: 'Beaches',
    icon: Icons.beach_access_rounded,
    categories: {'beach', 'coastal'},
  ),
  (label: 'Adventure', icon: Icons.hiking_rounded, categories: {'adventure'}),
  (
    label: 'Big cities',
    icon: Icons.location_city_rounded,
    categories: {'metropolis', 'urban'},
  ),
];

/// "hill_station" as shown to people: "Hill station".
String prettyCityCategory(String raw) {
  final words = raw.replaceAll('_', ' ').trim().toLowerCase();
  if (words.isEmpty) return words;
  return words[0].toUpperCase() + words.substring(1);
}
