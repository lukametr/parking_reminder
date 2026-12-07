import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:parking_reminder/config/maps_config.dart';
import 'package:parking_reminder/utils/external_maps.dart';
import 'package:parking_reminder/utils/location_disclosure_gate.dart';
import 'package:parking_reminder/utils/places_parser.dart';

/// Tbilisi centre; used when the device location is unavailable so the map still shows.
const LatLng kFallbackMapCenter = LatLng(41.7151, 44.8271);

class PlacesMapScreen extends StatefulWidget {
  final String title;
  final String placeType;
  final String keyword;
  final IconData icon;
  final Color? appBarColor;

  const PlacesMapScreen({
    super.key,
    required this.title,
    required this.placeType,
    required this.keyword,
    required this.icon,
    this.appBarColor,
  });

  @override
  State<PlacesMapScreen> createState() => _PlacesMapScreenState();
}

class _PlacesMapScreenState extends State<PlacesMapScreen> {
  GoogleMapController? _mapController;
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  LatLng _center = kFallbackMapCenter;
  bool _hasUserLocation = false;
  bool _locationPermitted = false;
  bool _isLocating = true;
  bool _isSearching = false;
  bool _searchDone = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    await _resolveLocation();
    if (!mounted) return;
    setState(() => _isLocating = false);
    await _searchNearbyPlaces();
  }

  Future<void> _resolveLocation() async {
    try {
      if (!mounted) return;
      if (!await ensureLocationDisclosureAccepted(context)) {
        _notice = 'ლოკაციის გარეშე რუკა თბილისის ცენტრზეა';
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        _notice = 'ჩართეთ ლოკაცია (GPS) ზუსტი შედეგებისთვის';
        await _useLastKnown();
        return;
      }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _notice = 'ლოკაციის ნებართვა არ არის მიცემული';
        return;
      }
      _locationPermitted = true;

      final Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      _setCenter(position);
    } catch (e) {
      debugPrint('Error getting location: $e');
      await _useLastKnown();
      if (!_hasUserLocation) {
        _notice = 'ვერ მოხერხდა მიმდინარე მდებარეობის განსაზღვრა';
      }
    }
  }

  Future<void> _useLastKnown() async {
    try {
      final Position? last = await Geolocator.getLastKnownPosition();
      if (last != null) _setCenter(last);
    } catch (_) {}
  }

  void _setCenter(Position p) {
    _center = LatLng(p.latitude, p.longitude);
    _hasUserLocation = true;
  }

  Future<void> _searchNearbyPlaces() async {
    if (_isSearching) return;
    setState(() => _isSearching = true);
    String? notice;
    try {
      final MapsCredentials creds = await MapsConfig.load();
      if (!creds.isConfigured) {
        notice = 'ძიება მიუწვდომელია (Maps გასაღები არ არის)';
        return;
      }
      final response = await http
          .post(
            Uri.parse('https://places.googleapis.com/v1/places:searchNearby'),
            headers: {
              'Content-Type': 'application/json',
              ...creds.requestHeaders,
              'X-Goog-FieldMask': PlacesParser.fieldMask,
            },
            body: json.encode({
              'locationRestriction': {
                'circle': {
                  'center': {
                    'latitude': _center.latitude,
                    'longitude': _center.longitude,
                  },
                  'radius': 5000.0,
                },
              },
              'includedTypes': [widget.placeType],
              'languageCode': 'ka',
              'maxResultCount': 20,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        debugPrint('Places HTTP ${response.statusCode}: ${response.body}');
        notice = 'ობიექტების ძიება ვერ მოხერხდა (HTTP ${response.statusCode})';
        return;
      }
      final List<PlaceResult> places = PlacesParser.parse(response.body);
      if (!mounted) return;
      setState(() {
        _markers = places
            .map(
              (PlaceResult p) => Marker(
                markerId: MarkerId(p.id),
                position: LatLng(p.lat, p.lng),
                infoWindow: InfoWindow(
                  title: p.name,
                  snippet: p.address,
                  onTap: () => _showRouteOptions(p),
                ),
                onTap: () => _showRouteOptions(p),
              ),
            )
            .toSet();
      });
    } catch (e) {
      debugPrint('Error searching places: $e');
      notice = 'ობიექტების ძიება ვერ მოხერხდა';
    } finally {
      if (mounted) {
        setState(() {
          _isSearching = false;
          _searchDone = true;
          if (notice != null) _notice = notice;
        });
      }
    }
  }

  void _showRouteOptions(PlaceResult place) {
    final LatLng destination = LatLng(place.lat, place.lng);
    showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                place.name,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              if (place.address != null) ...[
                const SizedBox(height: 4),
                Text(place.address!, textAlign: TextAlign.center),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _getDirections(destination, MapsTravelMode.driving, place.name);
                    },
                    icon: const Icon(Icons.directions_car),
                    label: const Text('ავტომობილით'),
                  ),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _getDirections(destination, MapsTravelMode.walking, place.name);
                    },
                    icon: const Icon(Icons.directions_walk),
                    label: const Text('ფეხით'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  _openExternal(destination, MapsTravelMode.driving, place.name);
                },
                icon: const Icon(Icons.map),
                label: const Text('Google Maps-ში გახსნა'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Draws the route in-app when the Directions API answers; otherwise hands off to
  /// Google Maps / a maps app / the browser so the button never silently does nothing.
  Future<void> _getDirections(
    LatLng destination,
    MapsTravelMode mode,
    String name,
  ) async {
    if (_hasUserLocation) {
      final List<LatLng>? points = await _fetchRoute(destination, mode);
      if (points != null && points.length > 1 && mounted) {
        setState(() {
          _polylines = {
            Polyline(
              polylineId: const PolylineId('route'),
              points: points,
              color: Colors.blue,
              width: 5,
            ),
          };
        });
        await _mapController?.animateCamera(
          CameraUpdate.newLatLngBounds(_getBounds(points), 50),
        );
        return;
      }
    }
    await _openExternal(destination, mode, name);
  }

  Future<List<LatLng>?> _fetchRoute(LatLng destination, MapsTravelMode mode) async {
    try {
      final MapsCredentials creds = await MapsConfig.load();
      if (!creds.isConfigured) return null;
      final Uri url = Uri.https('maps.googleapis.com', '/maps/api/directions/json', {
        'origin': '${_center.latitude},${_center.longitude}',
        'destination': '${destination.latitude},${destination.longitude}',
        'mode': mode == MapsTravelMode.walking ? 'walking' : 'driving',
        'key': creds.apiKey,
      });
      final response = await http
          .get(url, headers: creds.requestHeaders)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final dynamic data = json.decode(response.body);
      if (data is! Map || data['status'] != 'OK') {
        debugPrint('Directions status: ${data is Map ? data['status'] : data}');
        return null;
      }
      final String encoded = data['routes'][0]['overview_polyline']['points'] as String;
      return PlacesParser.decodePolyline(encoded);
    } catch (e) {
      debugPrint('Error getting directions: $e');
      return null;
    }
  }

  Future<void> _openExternal(
    LatLng destination,
    MapsTravelMode mode,
    String name,
  ) async {
    final bool opened = await ExternalMaps.openDirections(
      destination.latitude,
      destination.longitude,
      mode: mode,
      label: name,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('რუკის გახსნა ვერ მოხერხდა')),
      );
    }
  }

  LatLngBounds _getBounds(List<LatLng> points) {
    double minLat = points.first.latitude, maxLat = points.first.latitude;
    double minLng = points.first.longitude, maxLng = points.first.longitude;
    for (final LatLng p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    return LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color? appBarColor = widget.appBarColor;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: appBarColor,
        foregroundColor: appBarColor == null ? null : Colors.white,
      ),
      body: _isLocating
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                Positioned.fill(
                  child: GoogleMap(
                    initialCameraPosition: CameraPosition(
                      target: _center,
                      zoom: _hasUserLocation ? 15 : 12,
                    ),
                    onMapCreated: (GoogleMapController controller) {
                      _mapController = controller;
                    },
                    markers: _markers,
                    polylines: _polylines,
                    myLocationEnabled: _locationPermitted,
                    myLocationButtonEnabled: _locationPermitted,
                    onTap: (_) => setState(() => _polylines = {}),
                  ),
                ),
                if (_isSearching)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(),
                  ),
                if (_notice != null)
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 12,
                    child: Card(
                      color: Colors.amber.shade100,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                        child: Row(
                          children: [
                            Expanded(child: Text(_notice!)),
                            IconButton(
                              tooltip: 'ხელახლა ცდა',
                              icon: const Icon(Icons.refresh),
                              onPressed: () {
                                setState(() => _notice = null);
                                _searchNearbyPlaces();
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (_searchDone && _markers.isEmpty && _notice == null)
                  const Positioned(
                    bottom: 24,
                    left: 24,
                    right: 24,
                    child: Card(
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          'მახლობლად არაფერი ვერ მოიძებნა',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
