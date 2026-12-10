import 'dart:io';

/// Who the app says it is on the web: its name and where to reach its
/// makers. Wikimedia (Wikipedia and Commons, where place photos come from)
/// has refused requests without such a User-Agent since August 2025, and
/// OpenStreetMap's services ask for one too.
const appUserAgent = 'TabiApp/1.0 (https://github.com/jatinnsharma/tapi)';

/// Sends [appUserAgent] on every request made through dart:io, including
/// photo downloads by `Image.network`, which otherwise say only "Dart".
class AppHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..userAgent = appUserAgent;
}
