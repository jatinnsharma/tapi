import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/scenery.dart';
import '../../explore/domain/curated_places.dart';
import '../data/location_repository.dart';
import '../data/place_photos_service.dart';
import '../domain/location.dart';
import 'place_style.dart';

/// A small square picture of a place for a list, or the colours and icon of
/// its kind until there is one.
class PlaceThumb extends ConsumerWidget {
  const PlaceThumb({super.key, required this.place, this.size = 56});

  final ExploreLocation place;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = placeThumbUrl(ref, place);
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AppPhoto(url, gradient: place.category.gradient),
            if (url == null)
              Icon(place.category.icon, color: Colors.white, size: size * 0.42),
          ],
        ),
      ),
    );
  }
}

/// [place]'s own photo, or one looked up for it on Wikimedia (null while
/// looking or when there is none). A photo found for a saved place is stored
/// with it, so it's there next time.
String? placeThumbUrl(WidgetRef ref, ExploreLocation place) {
  final own = place.imageUrl;
  if (own != null && own.isNotEmpty) return own;
  final key = place.photosKey;
  ref.listen(placeThumbProvider(key), (_, next) {
    final found = next.value;
    if (found != null && !isCuratedId(place.id)) {
      ref
          .read(locationRepositoryProvider)
          .setImageUrlIfMissing(place.id, found)
          .catchError((Object _) {});
    }
  });
  return ref.watch(placeThumbProvider(key)).value;
}
