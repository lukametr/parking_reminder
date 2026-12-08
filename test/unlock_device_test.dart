import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/services/parking_monitor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel('com.lukacode.sosapp/monitor');

  void mockUnlock(Future<Object?> Function() answer) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      if (call.method == 'unlockDevice') return answer();
      return null;
    });
  }

  tearDown(() {
    ParkingMonitor.debugIsAndroid = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('returns the native unlock result', () async {
    ParkingMonitor.debugIsAndroid = true;
    mockUnlock(() async => true);
    expect(await ParkingMonitor.instance.unlockDevice(), isTrue);
    mockUnlock(() async => false);
    expect(await ParkingMonitor.instance.unlockDevice(), isFalse);
  });

  test('a bouncer left open does not block opening MSDA', () async {
    ParkingMonitor.debugIsAndroid = true;
    mockUnlock(() => Completer<Object?>().future);
    expect(
      await ParkingMonitor.instance.unlockDevice(
        timeout: const Duration(milliseconds: 50),
      ),
      isFalse,
    );
  });

  test('native error is treated as still locked', () async {
    ParkingMonitor.debugIsAndroid = true;
    mockUnlock(() async => throw PlatformException(code: 'x'));
    expect(await ParkingMonitor.instance.unlockDevice(), isFalse);
  });

  test('non-Android never waits for an unlock', () async {
    ParkingMonitor.debugIsAndroid = false;
    expect(await ParkingMonitor.instance.unlockDevice(), isTrue);
  });
}
