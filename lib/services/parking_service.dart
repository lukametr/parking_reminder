import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/parking_lot.dart';
import '../utils/lot_index.dart';
import 'parking_monitor.dart';

class ParkingService {
  ParkingService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  LotIndex? _index;
  DateTime? _lastCacheUpdate;

  /// Lots refresh from the server at most once per [serverRefresh]; otherwise
  /// the Firestore offline cache is used (no billed reads for ~2201 docs).
  static const Duration serverRefresh = Duration(hours: 24);
  static const String _serverSyncKey = 'lots_server_sync_ms';

  Future<List<ParkingLot>> getAllParkings({bool force = false}) async {
    if (!force &&
        _index != null &&
        _lastCacheUpdate != null &&
        DateTime.now().difference(_lastCacheUpdate!).inMinutes < 15) {
      return _index!.lots;
    }
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final int? lastServerMs = prefs.getInt(_serverSyncKey);
    final bool serverDue = force ||
        lastServerMs == null ||
        DateTime.now().millisecondsSinceEpoch - lastServerMs >
            serverRefresh.inMilliseconds;
    List<ParkingLot> lots = <ParkingLot>[];
    if (!serverDue) {
      try {
        lots = _parse(
          await _firestore
              .collection('parkings')
              .get(const GetOptions(source: Source.cache)),
        );
      } catch (_) {}
    }
    if (lots.isEmpty) {
      try {
        final QuerySnapshot<Map<String, dynamic>> snapshot =
            await _firestore.collection('parkings').get();
        lots = _parse(snapshot);
        if (lots.isNotEmpty && !snapshot.metadata.isFromCache) {
          await prefs.setInt(
            _serverSyncKey,
            DateTime.now().millisecondsSinceEpoch,
          );
        }
      } catch (_) {}
    }
    if (lots.isEmpty) return _index?.lots ?? <ParkingLot>[];
    _index = LotIndex(lots);
    _lastCacheUpdate = DateTime.now();
    try {
      await ParkingMonitor.instance.syncLots(lots);
    } catch (_) {}
    return lots;
  }

  List<ParkingLot> _parse(QuerySnapshot<Map<String, dynamic>> snapshot) {
    return snapshot.docs
        .map((QueryDocumentSnapshot<Map<String, dynamic>> doc) {
          final Map<String, dynamic> data = doc.data();
          final Object? location = data['location'];
          final Object? number = data['lotNumber'];
          if (location is! GeoPoint || number == null) return null;
          return ParkingLot(
            id: doc.id,
            lotNumber: '$number'.trim(),
            latitude: location.latitude,
            longitude: location.longitude,
          );
        })
        .whereType<ParkingLot>()
        .where(
          (ParkingLot e) =>
              e.lotNumber.isNotEmpty &&
              (e.latitude != 0 || e.longitude != 0) &&
              e.latitude.abs() <= 90 &&
              e.longitude.abs() <= 180,
        )
        .toList();
  }

  Future<List<String>> checkProximity(
    Position userLocation, {
    double proximityRadius = 8,
  }) async {
    await getAllParkings();
    final LotIndex? index = _index;
    if (index == null) return <String>[];
    final ParkingLot? lot = index.nearestWithin(
      userLocation.latitude,
      userLocation.longitude,
      radiusMeters: proximityRadius,
    );
    if (lot == null) return <String>[];
    return <String>[lot.lotNumber];
  }

  /// Local session only — do not write `user_parkings` while rules are open.
  Future<bool> saveUserParking({
    required String lotNumber,
    required double latitude,
    required double longitude,
    required DateTime startTime,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString('currentParkingLot', lotNumber);
    await prefs.setDouble('currentParkingLat', latitude);
    await prefs.setDouble('currentParkingLng', longitude);
    await prefs.setInt('currentParkingStart', startTime.millisecondsSinceEpoch);
    return true;
  }

  Future<Map<String, dynamic>?> getCurrentParking() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? lotNumber = prefs.getString('currentParkingLot');
    if (lotNumber == null) return null;
    return <String, dynamic>{
      'lotNumber': lotNumber,
      'latitude': prefs.getDouble('currentParkingLat'),
      'longitude': prefs.getDouble('currentParkingLng'),
      'startTime': DateTime.fromMillisecondsSinceEpoch(
        prefs.getInt('currentParkingStart') ?? 0,
      ),
    };
  }

  Future<bool> endParking() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove('currentParkingLot');
    await prefs.remove('currentParkingLat');
    await prefs.remove('currentParkingLng');
    await prefs.remove('currentParkingStart');
    return true;
  }
}
