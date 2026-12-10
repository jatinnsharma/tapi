import 'package:flutter_test/flutter_test.dart';
import 'package:real_world_exploration/core/network/app_user_agent.dart';
import 'package:real_world_exploration/features/locations/data/place_photos_service.dart';

void main() {
  test('the User-Agent names the app and how to reach its makers', () {
    // Wikimedia's policy: a name and a URL or email, not a library default.
    expect(appUserAgent, startsWith('TabiApp/'));
    expect(appUserAgent, contains('https://'));
    expect(appUserAgent, isNot(contains('com.example')));
  });

  test('every dart:io request, photo downloads included, sends it', () {
    final client = AppHttpOverrides().createHttpClient(null);
    addTearDown(client.close);
    expect(client.userAgent, appUserAgent);
  });

  test('card thumbnails use a standard Wikimedia width', () {
    expect(
      cardThumbUrl(
        'https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/K.jpg/960px-K.jpg',
      ),
      endsWith('/330px-K.jpg'),
    );
  });
}
