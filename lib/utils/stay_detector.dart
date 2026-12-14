import '../models/parking_lot.dart';
import 'detection_config.dart';
import 'lot_index.dart';

/// Dart mirror of native `StayDetector.kt` (the FGS is authoritative):
/// drive → ≥10 s stopped on one lot → leave the vehicle (AR exit, GPS walk-away,
/// or still parked after [DetectionConfig.parkedNoExit]) → prompt.
/// Fixes must already pass native `FixFilter.kt` (no stale, mock,
/// accuracy-less or teleporting fixes).
class StayPrompt {
  const StayPrompt(this.lot, this.lat, this.lng);
  final ParkingLot lot;
  final double lat;
  final double lng;
}

class _Dwell {
  _Dwell(this.anchor, this.since) : lastHit = since;
  final ParkingLot anchor;
  final DateTime since;
  DateTime lastHit;
  double sumLat = 0;
  double sumLng = 0;
  int n = 0;
  bool promoted = false;
  final Map<String, int> hits = <String, int>{};
  final Map<String, ParkingLot> lots = <String, ParkingLot>{};

  void add(Fix f, ParkingLot? lot) {
    lastHit = f.time;
    sumLat += f.lat;
    sumLng += f.lng;
    n++;
    if (lot != null) {
      hits[lot.id] = (hits[lot.id] ?? 0) + 1;
      lots[lot.id] = lot;
    }
  }

  ParkingLot best() {
    if (hits.isEmpty) return anchor;
    final String id =
        hits.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    return lots[id] ?? anchor;
  }
}

class _Candidate {
  _Candidate(this.lot, this.lat, this.lng, this.stopStart, this.ready);
  final ParkingLot lot;
  final double lat;
  final double lng;
  final DateTime stopStart;
  final DateTime ready;
}

class StayDetector {
  StayDetector(this.index);

  final LotIndex index;
  /// Kept for API parity with native; the GPS walk-away exit no longer depends on it.
  /// Kept for API parity with native; the GPS walk-away exit no longer depends on it.
  bool arPermitted = true;

  _Dwell? _dwell;
  _Candidate? _candidate;
  DateTime? _exitSignal;
  DateTime? _lastDriving;
  DateTime? _onFootSince;
  int _walkAway = 0;

  bool get isBusy => _dwell != null || _candidate != null;

  void reset() {
    _dwell = null;
    _candidate = null;
    _exitSignal = null;
    _walkAway = 0;
  }

  StayPrompt? onMotion(Motion motion, {bool exitTransition = false, required DateTime now}) {
    if (exitTransition) {
      _lastDriving = now;
      _exitSignal = now;
    } else if (motion == Motion.vehicle) {
      _lastDriving = now;
      _onFootSince = null;
      _exitSignal = null;
    } else if (motion == Motion.foot && _onFootSince == null) {
      _onFootSince = now;
      _exitSignal = now;
    }
    return _maybePrompt(now);
  }

  StayPrompt? onFix(Fix f) {
    final DateTime now = f.time;
    final double? acc = f.accuracyM;
    if (acc == null || acc > DetectionConfig.stayMaxAccuracyM) {
      _expire(now);
      return _maybePrompt(now);
    }
    final double? speed = f.speedMps;
    if (speed != null && speed >= DetectionConfig.driveSpeedMps) {
      _lastDriving = now;
      _onFootSince = null;
      reset();
      return null;
    }
    if (speed != null && speed >= DetectionConfig.stopSpeedMps) {
      _dwell = null;
      return _maybePrompt(now);
    }
    _checkWalkAway(f);
    final _Dwell? d = _dwell;
    if (d == null) {
      if (speed == null) return _maybePrompt(now);
      final ParkingLot? lot = index.nearestWithin(
        f.lat,
        f.lng,
        radiusMeters: DetectionConfig.matchRadiusM,
      );
      if (lot == null) return _maybePrompt(now);
      _dwell = _Dwell(lot, now)..add(f, lot);
    } else {
      final ParkingLot? lot = index.nearestWithin(
        f.lat,
        f.lng,
        radiusMeters: DetectionConfig.matchRadiusM,
      );
      final bool inHold = LotIndex.haversineMeters(
                f.lat,
                f.lng,
                d.anchor.latitude,
                d.anchor.longitude,
              ) <=
              DetectionConfig.holdRadiusM ||
          (lot != null &&
              LotIndex.haversineMeters(
                    lot.latitude,
                    lot.longitude,
                    d.anchor.latitude,
                    d.anchor.longitude,
                  ) <=
                  DetectionConfig.clusterRadiusM);
      if (inHold) {
        d.add(f, lot);
        final _Candidate? c = _candidate;
        if (c != null &&
            c.stopStart == d.since &&
            now.difference(d.since) >= DetectionConfig.parkedNoExit) {
          _exitSignal = now;
        }
      } else {
        _expire(now);
      }
    }
    final _Dwell? cur = _dwell;
    if (cur != null) _promote(cur, now);
    return _maybePrompt(now);
  }

  void _expire(DateTime now) {
    final _Dwell? d = _dwell;
    if (d != null && now.difference(d.lastHit) > DetectionConfig.maxMiss) {
      _dwell = null;
    }
  }

  void _promote(_Dwell d, DateTime now) {
    if (d.promoted || now.difference(d.since) < DetectionConfig.dwell) return;
    d.promoted = true;
    final DateTime? drove = _lastDriving;
    if (drove == null ||
        d.since.difference(drove) > DetectionConfig.drivingBeforeStop) {
      return;
    }
    _candidate =
        _Candidate(d.best(), d.sumLat / d.n, d.sumLng / d.n, d.since, now);
    _walkAway = 0;
  }

  void _checkWalkAway(Fix f) {
    final _Candidate? c = _candidate;
    if (c == null) return;
    final double? speed = f.speedMps;
    if (speed != null && speed > DetectionConfig.walkMaxSpeedMps) {
      _walkAway = 0;
      return;
    }
    final double dist = LotIndex.haversineMeters(f.lat, f.lng, c.lat, c.lng);
    if (dist >= DetectionConfig.walkAwayM) {
      _walkAway++;
      if (_walkAway >= 2) _exitSignal = f.time;
    } else {
      _walkAway = 0;
    }
  }

  StayPrompt? _maybePrompt(DateTime now) {
    final _Candidate? c = _candidate;
    if (c == null) return null;
    if (now.difference(c.ready) > DetectionConfig.candidateTtl) {
      _candidate = null;
      return null;
    }
    final DateTime? exit = _exitSignal;
    if (exit == null ||
        exit.isBefore(c.stopStart.subtract(DetectionConfig.exitLead))) {
      return null;
    }
    _candidate = null;
    _exitSignal = null;
    _walkAway = 0;
    return StayPrompt(c.lot, c.lat, c.lng);
  }
}
