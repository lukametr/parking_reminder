import 'dart:collection';

import 'detection_config.dart';
import 'lot_index.dart';

/// Dart mirror of native `LeaveDetector.kt` (the FGS is authoritative):
/// fires once when the car is driven (AR vehicle and/or sustained speed)
/// more than [DetectionConfig.exitBufferMeters] from the parked point.
/// Walking away never fires.
/// Fixes must already pass native `FixFilter.kt` (no stale, mock,
/// accuracy-less or teleporting fixes).
class LeaveDetector {
  LeaveDetector({required this.parkLat, required this.parkLng});

  final double parkLat;
  final double parkLng;

  bool _driving = false;
  double? _driveStartDist;
  int _fast = 0;
  int _far = 0;
  bool _fired = false;
  final ListQueue<(DateTime, double)> _recent = ListQueue<(DateTime, double)>();

  bool get isDriving => _driving;

  void onMotion(Motion motion, {bool exitTransition = false, required DateTime now}) {
    if (exitTransition || motion == Motion.foot) {
      _stopDriving();
    } else if (motion == Motion.vehicle) {
      _startDriving(now);
    }
  }

  bool onFix(Fix f) {
    if (_fired) return false;
    final double? acc = f.accuracyM;
    if (acc == null) return false;
    final double dist = LotIndex.haversineMeters(f.lat, f.lng, parkLat, parkLng);
    if (acc <= 100) {
      _recent.addLast((f.time, dist));
      while (_recent.isNotEmpty &&
          f.time.difference(_recent.first.$1) >
              DetectionConfig.driveStartLookback) {
        _recent.removeFirst();
      }
    }
    if (acc > DetectionConfig.leaveMaxAccuracyM) return false;
    final double? speed = f.speedMps;
    if (speed != null) {
      if (speed >= DetectionConfig.driveSpeedMps) {
        _fast++;
        if (_fast >= 3) _startDriving(f.time);
      } else if (speed < DetectionConfig.walkMaxSpeedMps) {
        _fast = 0;
      }
    }
    if (_driving && _driveStartDist == null) {
      _driveStartDist = _minRecent(f.time);
    }
    final bool startOk =
        (_driveStartDist ?? double.maxFinite) <= DetectionConfig.driveStartMaxM;
    if (_driving && startOk && dist > DetectionConfig.exitBufferMeters) {
      _far++;
      if (_far >= 2) {
        _fired = true;
        return true;
      }
    } else {
      _far = 0;
    }
    return false;
  }

  void _startDriving(DateTime now) {
    if (_driving) return;
    _driving = true;
    _driveStartDist = _minRecent(now);
  }

  void _stopDriving() {
    _driving = false;
    _driveStartDist = null;
    _fast = 0;
    _far = 0;
  }

  double? _minRecent(DateTime now) {
    double? best;
    for (final (DateTime t, double d) in _recent) {
      if (now.difference(t) > DetectionConfig.driveStartLookback) continue;
      if (best == null || d < best) best = d;
    }
    return best;
  }
}
