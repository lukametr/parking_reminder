import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/services/parking_monitor.dart';
import 'package:parking_reminder/widgets/monitor_health_card.dart';

Map<String, Object?> _ok() => <String, Object?>{
      'notificationsAllowed': true,
      'canUseFullScreenIntent': true,
      'ignoringBatteryOptimizations': true,
      'fgsRunning': true,
      'monitorWanted': true,
      'fineLocation': true,
      'backgroundLocation': true,
      'activityRecognition': true,
      'locationEnabled': true,
      'powerSaveMode': false,
      'locationPowerSaveMode': 0,
      'manufacturer': 'google',
    };

List<HealthAction> _actions(Map<String, Object?> raw, {bool oemOpened = false}) =>
    healthIssues(MonitorHealth(raw), oemOpened: oemOpened)
        .map((HealthIssue i) => i.action)
        .toList();

void main() {
  test('healthy device shows no card', () {
    expect(_actions(_ok()), isEmpty);
  });

  test('battery saver that limits location is reported', () {
    expect(
      _actions(_ok()
        ..['powerSaveMode'] = true
        ..['locationPowerSaveMode'] = 1),
      <HealthAction>[HealthAction.batterySaver],
    );
  });

  test('battery saver that leaves location alone is not reported', () {
    expect(_actions(_ok()..['powerSaveMode'] = true), isEmpty);
  });

  test('stopped monitor and missing exemption are reported, most severe first', () {
    expect(
      _actions(_ok()
        ..['fgsRunning'] = false
        ..['ignoringBatteryOptimizations'] = false),
      <HealthAction>[HealthAction.restartMonitor, HealthAction.batteryOptimization],
    );
  });

  test('aggressive OEM hint disappears after the settings were opened', () {
    final Map<String, Object?> raw = _ok()..['manufacturer'] = 'xiaomi';
    expect(_actions(raw), <HealthAction>[HealthAction.oemPower]);
    expect(_actions(raw, oemOpened: true), isEmpty);
  });

  test('non-Android (empty map) shows nothing', () {
    expect(healthIssues(const MonitorHealth(<String, Object?>{}), oemOpened: false), isEmpty);
  });
}
