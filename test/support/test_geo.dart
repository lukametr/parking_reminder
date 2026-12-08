import 'dart:math' as math;

import 'package:parking_reminder/models/parking_lot.dart';
import 'package:parking_reminder/utils/detection_config.dart';

const double baseLat = 41.7;
const double baseLng = 44.8;
final DateTime t0 = DateTime.utc(2026, 1, 1);

(double, double) at(double east, [double north = 0]) {
  final double dLat = north / 111320.0;
  final double dLng = east / (111320.0 * math.cos(baseLat * math.pi / 180));
  return (baseLat + dLat, baseLng + dLng);
}

ParkingLot lot(String id, double east, [double north = 0]) {
  final (double lat, double lng) = at(east, north);
  return ParkingLot(id: id, lotNumber: id, latitude: lat, longitude: lng);
}

DateTime ts(double sec) => t0.add(Duration(milliseconds: (sec * 1000).round()));

Fix fix({
  required double east,
  double north = 0,
  required double tSec,
  double? speed = 0,
  double? acc = 5,
}) {
  final (double lat, double lng) = at(east, north);
  return Fix(lat: lat, lng: lng, accuracyM: acc, speedMps: speed, time: ts(tSec));
}
