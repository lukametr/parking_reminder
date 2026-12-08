import 'package:shared_preferences/shared_preferences.dart';

import '../utils/detection_config.dart';
import 'parking_monitor.dart';

/// Local "I started paid parking in the official app" session.
/// No countdown — Tbilisi zonal parking is billed continuously per minute.
///
/// The native FGS owns the session and the leave rule (drive away
/// > [exitBufferMeters]; walking never counts) and posts the only leave
/// notification. This class mirrors that state for the UI and reacts to the
/// native `left` event; it never detects or notifies on its own.
class ParkingSessionTracker {
  ParkingSessionTracker({
    this.exitBufferMeters = DetectionConfig.exitBufferMeters,
    this.onLeftLot,
  });

  final double exitBufferMeters;
  final void Function(String lot)? onLeftLot;

  String? _activeLot;

  String? get activeLot => _activeLot;
  bool get hasActiveSession => _activeLot != null;

  /// Adopts the native session; clears a stale local copy when the native
  /// service already ended it (e.g. leave fired while the UI was dead).
  Future<void> restore() async {
    final NativeSession? native = await ParkingMonitor.instance.getSession();
    if (native == null) {
      _activeLot = null;
      await _clearLocal();
      return;
    }
    _activeLot = native.lot;
    await _saveLocal(native.lot, native.latitude, native.longitude);
  }

  Future<void> beginSession({
    required String lotNumber,
    required double latitude,
    required double longitude,
  }) async {
    _activeLot = lotNumber;
    await _saveLocal(lotNumber, latitude, longitude);
    await ParkingMonitor.instance.setSession(
      lotNumber: lotNumber,
      latitude: latitude,
      longitude: longitude,
    );
  }

  /// Native service reported that the car was driven away from [lot].
  Future<void> onNativeLeft(String lot) async {
    if (_activeLot == null) return;
    _activeLot = null;
    await _clearLocal();
    onLeftLot?.call(lot);
  }

  Future<void> endSession() async {
    _activeLot = null;
    await _clearLocal();
    await ParkingMonitor.instance.clearSession();
  }

  Future<void> _saveLocal(String lot, double lat, double lng) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString('currentParkingLot', lot);
    await prefs.setDouble('currentParkingLat', lat);
    await prefs.setDouble('currentParkingLng', lng);
  }

  Future<void> _clearLocal() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove('currentParkingLot');
    await prefs.remove('currentParkingLat');
    await prefs.remove('currentParkingLng');
    await prefs.remove('currentParkingStart');
  }
}
