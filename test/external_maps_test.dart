import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/utils/external_maps.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  const double lat = 41.7151;
  const double lng = 44.8271;

  test('android tries Google Maps navigation, geo, then browser', () {
    final List<MapsLaunchAttempt> a = ExternalMaps.attempts(
      lat,
      lng,
      mode: MapsTravelMode.walking,
      label: 'აფთიაქი',
      platform: TargetPlatform.android,
    );
    expect(a.map((MapsLaunchAttempt x) => x.uri.scheme).toList(),
        <String>['google.navigation', 'geo', 'https', 'https']);
    expect(a[0].uri.toString(), 'google.navigation:q=$lat,$lng&mode=w');
    expect(a[1].uri.toString(), startsWith('geo:$lat,$lng?q=$lat,$lng('));
    expect(a[2].mode, LaunchMode.externalApplication);
    expect(a[3].mode, LaunchMode.inAppBrowserView);
  });

  test('non-android goes straight to browser maps', () {
    final List<MapsLaunchAttempt> a =
        ExternalMaps.attempts(lat, lng, platform: TargetPlatform.iOS);
    expect(a.every((MapsLaunchAttempt x) => x.uri.scheme == 'https'), isTrue);
  });

  test('web directions URL uses Maps URLs api=1', () {
    final Uri u = ExternalMaps.webDirectionsUri(lat, lng, MapsTravelMode.driving);
    expect(u.host, 'www.google.com');
    expect(u.path, '/maps/dir/');
    expect(u.queryParameters['api'], '1');
    expect(u.queryParameters['destination'], '$lat,$lng');
    expect(u.queryParameters['travelmode'], 'driving');
  });

  test('falls back to browser when Google Maps and geo apps are missing', () async {
    final List<String> tried = <String>[];
    final bool ok = await ExternalMaps.openDirections(
      lat,
      lng,
      platform: TargetPlatform.android,
      opener: (Uri uri, LaunchMode mode) async {
        tried.add(uri.scheme);
        if (uri.scheme == 'google.navigation') throw Exception('no activity');
        return uri.scheme == 'https';
      },
    );
    expect(ok, isTrue);
    expect(tried, <String>['google.navigation', 'geo', 'https']);
  });

  test('reports failure when nothing can open', () async {
    final bool ok = await ExternalMaps.openDirections(
      lat,
      lng,
      platform: TargetPlatform.android,
      opener: (Uri uri, LaunchMode mode) async => false,
    );
    expect(ok, isFalse);
  });
}
