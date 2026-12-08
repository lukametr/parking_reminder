import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/utils/detection_config.dart';
import 'package:parking_reminder/utils/leave_detector.dart';

import 'support/test_geo.dart';

/// Same scenarios as native LeaveDetectorTest.kt.
void main() {
  late LeaveDetector d;
  late int fired;

  setUp(() {
    final (double lat, double lng) = at(0);
    d = LeaveDetector(parkLat: lat, parkLng: lng);
    fired = 0;
  });

  void feed(Fix f) {
    if (d.onFix(f)) fired++;
  }

  double walk(double from, double to, double start, {double speed = 1.4}) {
    double t = start;
    for (double x = from; x < to; x += speed * 5) {
      feed(fix(east: x, tSec: t, speed: speed, acc: 8));
      t += 5;
    }
    return t;
  }

  double drive(double from, double to, double start) {
    double t = start;
    for (double x = from; x < to; x += 36) {
      feed(fix(east: x, tSec: t, speed: 12, acc: 6));
      t += 3;
    }
    return t;
  }

  test('leave buffer is 200 m', () {
    expect(DetectionConfig.exitBufferMeters, 200);
  });

  test('walking 400 m away never fires', () {
    feed(fix(east: 0, tSec: 0));
    walk(0, 400, 1);
    expect(fired, 0);
  });

  test('driving away past 200 m fires exactly once', () {
    feed(fix(east: 0, tSec: 0));
    drive(0, 1000, 10);
    expect(fired, 1);
  });

  test('activity recognition vehicle plus distance fires', () {
    feed(fix(east: 0, tSec: 0, speed: null));
    d.onMotion(Motion.vehicle, now: ts(5));
    feed(fix(east: 150, tSec: 20, speed: null, acc: 10));
    feed(fix(east: 220, tSec: 25, speed: null, acc: 10));
    expect(fired, 0);
    feed(fix(east: 260, tSec: 28, speed: null, acc: 10));
    expect(fired, 1);
  });

  test('bad accuracy jump while parked does not fire', () {
    feed(fix(east: 0, tSec: 0));
    d.onMotion(Motion.vehicle, now: ts(1));
    feed(fix(east: 400, tSec: 5, acc: 250));
    feed(fix(east: 380, tSec: 8, acc: 180));
    expect(fired, 0);
  });

  test('walking away then a taxi far from the lot does not fire', () {
    feed(fix(east: 0, tSec: 0));
    double t = walk(0, 600, 1);
    for (int i = 0; i < 80; i++) {
      feed(fix(east: 600, tSec: t, acc: 10));
      t += 5;
    }
    d.onMotion(Motion.vehicle, now: ts(t));
    drive(600, 2000, t);
    expect(fired, 0);
  });
}
