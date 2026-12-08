import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/parking_lot.dart';

/// Talks to the native Fused Location + Activity Recognition foreground service.
class ParkingMonitor {
  ParkingMonitor._();
  static final ParkingMonitor instance = ParkingMonitor._();

  /// Tests on the host VM set this to exercise the Android channel paths.
  @visibleForTesting
  static bool? debugIsAndroid;
  static bool get _android => debugIsAndroid ?? Platform.isAndroid;

  static const MethodChannel _methods =
      MethodChannel('com.lukacode.sosapp/monitor');
  static const EventChannel _events =
      EventChannel('com.lukacode.sosapp/monitor_events');

  Stream<MonitorEvent>? _eventStream;

  Stream<MonitorEvent> get events {
    return _eventStream ??= _events.receiveBroadcastStream().map((dynamic raw) {
      final Map<Object?, Object?> map = raw as Map<Object?, Object?>;
      return MonitorEvent(
        type: map['type'] as String? ?? '',
        lots: ((map['lots'] as List<dynamic>?) ?? <dynamic>[])
            .map((dynamic e) => e.toString())
            .toList(),
        latitude: (map['lat'] as num?)?.toDouble(),
        longitude: (map['lng'] as num?)?.toDouble(),
      );
    });
  }

  Future<void> syncLots(List<ParkingLot> lots) async {
    if (!_android || lots.isEmpty) return;
    await _methods.invokeMethod<void>(
      'syncLots',
      jsonEncode(lots.map((ParkingLot e) => e.toNativeMap()).toList()),
    );
  }

  Future<void> start() async {
    if (!_android) return;
    await _methods.invokeMethod<void>('start');
  }

  Future<void> stop() async {
    if (!_android) return;
    await _methods.invokeMethod<void>('stop');
  }

  /// Stop FGS, drop the ongoing notification, and kill the process.
  Future<void> shutdownAndExit() async {
    if (!_android) {
      exit(0);
    }
    try {
      await _methods.invokeMethod<void>('shutdownAndExit');
    } catch (_) {}
    exit(0);
  }

  Future<bool> hasAlwaysLocation() async {
    if (!_android) return false;
    return await _methods.invokeMethod<bool>('hasAlwaysLocation') ?? false;
  }

  Future<void> openLocationSettings() async {
    if (!_android) return;
    await _methods.invokeMethod<void>('openLocationSettings');
  }

  /// Native session (single source of truth); null when none.
  Future<NativeSession?> getSession() async {
    if (!_android) return null;
    final Object? raw = await _methods.invokeMethod<Object>('getSession');
    if (raw is! Map) return null;
    final String? lot = raw['lot'] as String?;
    final double? lat = (raw['lat'] as num?)?.toDouble();
    final double? lng = (raw['lng'] as num?)?.toDouble();
    if (lot == null || lat == null || lng == null) return null;
    return NativeSession(lot: lot, latitude: lat, longitude: lng);
  }

  Future<void> setSession({
    required String lotNumber,
    required double latitude,
    required double longitude,
  }) async {
    if (!_android) return;
    await _methods.invokeMethod<void>('setSession', <String, Object>{
      'lot': lotNumber,
      'lat': latitude,
      'lng': longitude,
    });
  }

  Future<void> clearSession() async {
    if (!_android) return;
    await _methods.invokeMethod<void>('clearSession');
  }

  Future<void> declinePrompt({
    required String lots,
    required double latitude,
    required double longitude,
  }) async {
    if (!_android) return;
    await _methods.invokeMethod<void>('declinePrompt', <String, Object>{
      'lots': lots,
      'lat': latitude,
      'lng': longitude,
    });
  }

  /// Fresh (≤10 min) stay prompt saved by the native service, or null.
  Future<PendingPrompt?> consumePendingPrompt() async {
    if (!_android) return null;
    final Object? raw = await _methods.invokeMethod<Object>('consumePendingPrompt');
    if (raw is! Map) return null;
    final String? lots = raw['lots'] as String?;
    if (lots == null || lots.isEmpty) return null;
    return PendingPrompt(
      lots: lots,
      latitude: (raw['lat'] as num?)?.toDouble(),
      longitude: (raw['lng'] as num?)?.toDouble(),
    );
  }

  /// Stay prompts the native service showed since the last call (analytics).
  Future<int> drainPromptCount() async {
    if (!_android) return 0;
    return await _methods.invokeMethod<int>('drainPromptCount') ?? 0;
  }

  /// Native readiness: permissions, notifications, FSI, battery, FGS state.
  Future<MonitorHealth> health() async {
    if (!_android) return const MonitorHealth(<String, Object?>{});
    final Object? raw = await _methods.invokeMethod<Object>('monitorHealth');
    if (raw is Map) {
      return MonitorHealth(
        raw.map((Object? k, Object? v) => MapEntry(k.toString(), v)),
      );
    }
    return const MonitorHealth(<String, Object?>{});
  }

  Future<void> openFullScreenIntentSettings() async {
    if (!_android) return;
    await _methods.invokeMethod<void>('openFullScreenIntentSettings');
  }

  Future<void> openBatteryOptimizationSettings() async {
    if (!_android) return;
    await _methods.invokeMethod<void>('openBatteryOptimizationSettings');
  }

  Future<void> openBatterySaverSettings() async {
    if (!_android) return;
    await _methods.invokeMethod<void>('openBatterySaverSettings');
  }

  Future<void> openNotificationSettings() async {
    if (!_android) return;
    await _methods.invokeMethod<void>('openNotificationSettings');
  }

  /// OEM autostart / background manager; false when only app details opened.
  Future<bool> openOemPowerSettings() async {
    if (!_android) return false;
    return await _methods.invokeMethod<bool>('openOemPowerSettings') ?? false;
  }

  /// Asks for the PIN / fingerprint when the phone is locked; true when unlocked.
  /// Gives up after [timeout] so a prompt left on the lock screen cannot hang.
  Future<bool> unlockDevice({
    Duration timeout = const Duration(seconds: 60),
  }) async {
    if (!_android) return true;
    try {
      return await _methods
              .invokeMethod<bool>('unlockDevice')
              .timeout(timeout, onTimeout: () => false) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<String?> ensureAlertChannels() async {
    if (!_android) return null;
    return _methods.invokeMethod<String>('ensureAlertChannels');
  }
}

class MonitorEvent {
  const MonitorEvent({
    required this.type,
    required this.lots,
    this.latitude,
    this.longitude,
  });

  /// `prompt` (stay offer) or `left` (leave reminder fired natively).
  final String type;
  final List<String> lots;
  final double? latitude;
  final double? longitude;
}

class NativeSession {
  const NativeSession({
    required this.lot,
    required this.latitude,
    required this.longitude,
  });

  final String lot;
  final double latitude;
  final double longitude;
}

class PendingPrompt {
  const PendingPrompt({required this.lots, this.latitude, this.longitude});

  final String lots;
  final double? latitude;
  final double? longitude;
}

/// Typed view of the native `monitorHealth` map.
class MonitorHealth {
  const MonitorHealth(this.raw);

  final Map<String, Object?> raw;

  bool _b(String k, {bool def = true}) => raw[k] is bool ? raw[k]! as bool : def;

  bool get isEmpty => raw.isEmpty;
  bool get notificationsAllowed => _b('notificationsAllowed');
  bool get canUseFullScreenIntent => _b('canUseFullScreenIntent');
  bool get ignoringBatteryOptimizations => _b('ignoringBatteryOptimizations');
  bool get keyguardLocked => _b('keyguardLocked', def: false);
  bool get fgsRunning => _b('fgsRunning');
  bool get monitorWanted => _b('monitorWanted', def: false);
  bool get fineLocation => _b('fineLocation');
  bool get backgroundLocation => _b('backgroundLocation');
  bool get activityRecognition => _b('activityRecognition');
  bool get locationEnabled => _b('locationEnabled');
  bool get powerSaveMode => _b('powerSaveMode', def: false);
  int get locationPowerSaveMode => (raw['locationPowerSaveMode'] as int?) ?? 0;
  String get manufacturer => (raw['manufacturer'] as String?) ?? '';

  /// Battery Saver modes that cut GPS for a screen-off phone (1, 2, 4) or
  /// limit it to foreground apps (3).
  bool get batterySaverLimitsLocation =>
      powerSaveMode && locationPowerSaveMode != 0;

  bool get isAggressiveOem => const <String>[
        'xiaomi',
        'redmi',
        'poco',
        'huawei',
        'honor',
        'oppo',
        'realme',
        'oneplus',
        'vivo',
        'iqoo',
        'samsung',
      ].any(manufacturer.contains);
}
