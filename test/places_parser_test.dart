import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/config/maps_config.dart';
import 'package:parking_reminder/utils/places_parser.dart';

void main() {
  test('field mask requests place ids', () {
    expect(PlacesParser.fieldMask.split(','), contains('places.id'));
  });

  test('empty searchNearby response is an empty list, not an error', () {
    expect(PlacesParser.parse('{}'), isEmpty);
  });

  test('parses places and skips malformed entries', () {
    const String body = '''
{"places":[
  {"id":"a1","displayName":{"text":"აფთიაქი 1"},"formattedAddress":"Rustaveli 1",
   "location":{"latitude":41.7,"longitude":44.8}},
  {"displayName":{"text":"No id"},"location":{"latitude":41,"longitude":44}},
  {"id":"bad","displayName":{"text":"No location"}}
]}''';
    final List<PlaceResult> places = PlacesParser.parse(body);
    expect(places, hasLength(2));
    expect(places[0].id, 'a1');
    expect(places[0].name, 'აფთიაქი 1');
    expect(places[0].address, 'Rustaveli 1');
    expect(places[1].id, isNotEmpty);
    expect(places[1].lat, 41.0);
  });

  test('decodes Google encoded polyline', () {
    final points = PlacesParser.decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(points, hasLength(3));
    expect(points[0].latitude, closeTo(38.5, 1e-6));
    expect(points[0].longitude, closeTo(-120.2, 1e-6));
    expect(points[2].latitude, closeTo(43.252, 1e-6));
  });

  test('Android restriction headers are sent only when known', () {
    const MapsCredentials bare = MapsCredentials(apiKey: 'k');
    expect(bare.requestHeaders.keys, <String>['X-Goog-Api-Key']);
    const MapsCredentials full = MapsCredentials(
      apiKey: 'k',
      androidPackage: 'com.lukacode.sosapp',
      androidCertSha1: 'AB12',
    );
    expect(full.requestHeaders['X-Android-Package'], 'com.lukacode.sosapp');
    expect(full.requestHeaders['X-Android-Cert'], 'AB12');
    expect(const MapsCredentials(apiKey: '').isConfigured, isFalse);
  });
}
