import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/services/parking_monitor.dart';
import 'package:parking_reminder/services/parking_session_tracker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel('com.lukacode.sosapp/monitor');
  Map<String, Object>? nativeSession;
  final List<String> calls = <String>[];

  setUpAll(() => ParkingMonitor.debugIsAndroid = true);
  tearDownAll(() => ParkingMonitor.debugIsAndroid = null);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    nativeSession = null;
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'getSession':
          return nativeSession;
        case 'setSession':
          final Map<Object?, Object?> a = call.arguments as Map<Object?, Object?>;
          nativeSession = <String, Object>{
            'lot': a['lot']! as String,
            'lat': a['lat']! as double,
            'lng': a['lng']! as double,
          };
          return null;
        case 'clearSession':
          nativeSession = null;
          return null;
      }
      return null;
    });
  });

  test('beginSession hands the session to native without a countdown', () async {
    final ParkingSessionTracker t = ParkingSessionTracker();
    await t.beginSession(lotNumber: 'A010', latitude: 41.7, longitude: 44.8);
    expect(t.activeLot, 'A010');
    expect(nativeSession?['lot'], 'A010');
    await t.endSession();
    expect(t.activeLot, isNull);
    expect(nativeSession, isNull);
  });

  test('restore drops a stale local session the native side already ended', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'currentParkingLot': 'B12',
      'currentParkingLat': 41.7,
      'currentParkingLng': 44.8,
    });
    final ParkingSessionTracker t = ParkingSessionTracker();
    await t.restore();
    expect(t.activeLot, isNull);
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('currentParkingLot'), isNull);
    expect(calls, isNot(contains('setSession')));
  });

  test('restore adopts the native session', () async {
    nativeSession = <String, Object>{'lot': 'C01', 'lat': 41.7, 'lng': 44.8};
    final ParkingSessionTracker t = ParkingSessionTracker();
    await t.restore();
    expect(t.activeLot, 'C01');
  });

  test('native left event ends the session once and calls back', () async {
    final List<String> left = <String>[];
    final ParkingSessionTracker t = ParkingSessionTracker(onLeftLot: left.add);
    await t.beginSession(lotNumber: 'D7', latitude: 41.7, longitude: 44.8);
    await t.onNativeLeft('D7');
    await t.onNativeLeft('D7');
    expect(left, <String>['D7']);
    expect(t.activeLot, isNull);
  });
}
