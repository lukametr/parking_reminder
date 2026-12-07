import 'dart:convert';

import 'package:google_maps_flutter/google_maps_flutter.dart';

class PlaceResult {
  const PlaceResult({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    this.address,
  });

  final String id;
  final String name;
  final double lat;
  final double lng;
  final String? address;
}

/// Parses Places API (New) `places:searchNearby` responses.
class PlacesParser {
  /// The API only returns masked fields; `places.id` must be listed for marker ids.
  static const String fieldMask =
      'places.id,places.displayName,places.location,places.formattedAddress';

  /// An empty result is `{}` (no `places` key). Malformed entries are skipped.
  static List<PlaceResult> parse(String body) {
    final dynamic data = json.decode(body);
    if (data is! Map) return const <PlaceResult>[];
    final dynamic places = data['places'];
    if (places is! List) return const <PlaceResult>[];

    final List<PlaceResult> out = <PlaceResult>[];
    for (int i = 0; i < places.length; i++) {
      final dynamic place = places[i];
      if (place is! Map) continue;
      final dynamic location = place['location'];
      if (location is! Map) continue;
      final dynamic lat = location['latitude'];
      final dynamic lng = location['longitude'];
      if (lat is! num || lng is! num) continue;
      final dynamic display = place['displayName'];
      final String name =
          (display is Map ? display['text'] as String? : null) ?? '';
      final String id = (place['id'] as String?) ?? 'place_${i}_${lat}_$lng';
      out.add(
        PlaceResult(
          id: id,
          name: name,
          lat: lat.toDouble(),
          lng: lng.toDouble(),
          address: place['formattedAddress'] as String?,
        ),
      );
    }
    return out;
  }

  static List<LatLng> decodePolyline(String encoded) {
    final List<LatLng> points = <LatLng>[];
    int index = 0;
    final int len = encoded.length;
    int lat = 0, lng = 0;

    while (index < len) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1F) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1F) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      points.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }
}
