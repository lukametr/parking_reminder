import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

enum MapsTravelMode { driving, walking }

typedef UrlOpener = Future<bool> Function(Uri uri, LaunchMode mode);

class MapsLaunchAttempt {
  const MapsLaunchAttempt(this.uri, this.mode);
  final Uri uri;
  final LaunchMode mode;
}

/// Opens turn-by-turn directions outside the app.
///
/// Order on Android: Google Maps navigation intent, then any `geo:` maps app, then
/// Google Maps in the browser. `canLaunchUrl` is not used as a gate: without matching
/// `<queries>` it returns false on Android 11+ even when the app is installed.
class ExternalMaps {
  static Uri googleNavigationUri(
    double lat,
    double lng,
    MapsTravelMode mode,
  ) =>
      Uri.parse(
        'google.navigation:q=$lat,$lng&mode=${mode == MapsTravelMode.walking ? 'w' : 'd'}',
      );

  static Uri geoUri(double lat, double lng, {String? label}) {
    final String query = (label == null || label.trim().isEmpty)
        ? '$lat,$lng'
        : '$lat,$lng(${Uri.encodeComponent(label.trim())})';
    return Uri.parse('geo:$lat,$lng?q=$query');
  }

  static Uri webDirectionsUri(
    double lat,
    double lng,
    MapsTravelMode mode,
  ) =>
      Uri.https('www.google.com', '/maps/dir/', <String, String>{
        'api': '1',
        'destination': '$lat,$lng',
        'travelmode': mode == MapsTravelMode.walking ? 'walking' : 'driving',
      });

  static List<MapsLaunchAttempt> attempts(
    double lat,
    double lng, {
    MapsTravelMode mode = MapsTravelMode.driving,
    String? label,
    TargetPlatform? platform,
  }) {
    final Uri web = webDirectionsUri(lat, lng, mode);
    final bool android =
        !kIsWeb && (platform ?? defaultTargetPlatform) == TargetPlatform.android;
    return <MapsLaunchAttempt>[
      if (android) ...<MapsLaunchAttempt>[
        MapsLaunchAttempt(
          googleNavigationUri(lat, lng, mode),
          LaunchMode.externalNonBrowserApplication,
        ),
        MapsLaunchAttempt(
          geoUri(lat, lng, label: label),
          LaunchMode.externalNonBrowserApplication,
        ),
      ],
      MapsLaunchAttempt(web, LaunchMode.externalApplication),
      MapsLaunchAttempt(web, LaunchMode.inAppBrowserView),
    ];
  }

  /// Returns true once one attempt opened something.
  static Future<bool> openDirections(
    double lat,
    double lng, {
    MapsTravelMode mode = MapsTravelMode.driving,
    String? label,
    TargetPlatform? platform,
    UrlOpener? opener,
  }) async {
    final UrlOpener open =
        opener ?? (Uri uri, LaunchMode m) => launchUrl(uri, mode: m);
    for (final MapsLaunchAttempt a
        in attempts(lat, lng, mode: mode, label: label, platform: platform)) {
      try {
        if (await open(a.uri, a.mode)) return true;
      } catch (e) {
        debugPrint('maps launch failed for ${a.uri.scheme}: $e');
      }
    }
    return false;
  }
}
