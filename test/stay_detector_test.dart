import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/models/parking_lot.dart';
import 'package:parking_reminder/utils/detection_config.dart';
import 'package:parking_reminder/utils/lot_index.dart';
import 'package:parking_reminder/utils/stay_detector.dart';

import 'support/test_geo.dart';

/// Same scenarios as native StayDetectorTest.kt.
void main() {
  late StayDetector d;
  late List<StayPrompt> prompts;

  setUp(() {
    d = StayDetector(LotIndex(<ParkingLot>[
      lot('A1', 0),
      lot('B2', 6),
      lot('FAR', 500),
    ]));
    prompts = <StayPrompt>[];
  });

  void feed(Fix f) {
    final StayPrompt? p = d.onFix(f);
    if (p != null) prompts.add(p);
  }

  void motion(Motion m, double tSec, {bool exit = false}) {
    final StayPrompt? p = d.onMotion(m, exitTransition: exit, now: ts(tSec));
    if (p != null) prompts.add(p);
  }

  void driveIn(double tEnd) {
    for (double t = tEnd - 30; t < tEnd; t += 3) {
      feed(fix(east: 1 - (tEnd - t) * 10, north: -4, tSec: t, speed: 10));
    }
  }

  void stopOnLot(double start, int seconds) {
    for (double t = start; t <= start + seconds; t += 3) {
      feed(fix(east: 1, north: -3, tSec: t, speed: 0.2));
    }
  }

  test('parks after driving and leaves the vehicle -> prompts nearest lot', () {
    driveIn(100);
    stopOnLot(100, 15);
    expect(prompts, isEmpty);
    motion(Motion.vehicle, 118, exit: true);
    expect(prompts.single.lot.lotNumber, 'A1');
  });

  test('red light: long stop on a lot then drive off -> no prompt', () {
    driveIn(100);
    stopOnLot(100, 60);
    feed(fix(east: 20, north: -4, tSec: 165, speed: 8));
    motion(Motion.foot, 200);
    expect(prompts, isEmpty);
  });

  test('no driving before the stop -> no prompt', () {
    stopOnLot(100, 60);
    motion(Motion.foot, 170);
    expect(prompts, isEmpty);
  });

  test('bad or missing accuracy and unknown speed cannot start a dwell', () {
    driveIn(100);
    for (double t = 100; t <= 130; t += 3) {
      feed(fix(east: 1, north: -3, tSec: t, acc: 35));
      feed(fix(east: 1, north: -3, tSec: t + 1, acc: null));
      feed(fix(east: 1, north: -3, tSec: t + 2, speed: null));
    }
    motion(Motion.foot, 131);
    expect(prompts, isEmpty);
  });

  test('jitter between adjacent lots and a short dropout keep the dwell', () {
    driveIn(100);
    const List<double> xs = <double>[1, 4, 1.5, 30, 2, 0.5, 3.5];
    for (int i = 0; i < xs.length; i++) {
      feed(fix(east: xs[i], north: -3, tSec: 100.0 + i * 2, speed: 0.3));
    }
    motion(Motion.foot, 114);
    expect(prompts.single.lot.lotNumber, 'A1');
  });

  test('without activity recognition, walking away from the car prompts', () {
    d.arPermitted = false;
    driveIn(100);
    stopOnLot(100, 12);
    feed(fix(east: 1, north: 30, tSec: 140, speed: 1.3));
    expect(prompts, isEmpty);
    feed(fix(east: 1, north: 40, tSec: 147, speed: 1.3));
    expect(prompts.single.lot.lotNumber, 'A1');
  });

  test('repeated on-foot updates while walking do not re-arm the exit', () {
    driveIn(100);
    motion(Motion.foot, 101);
    stopOnLot(150, 15);
    motion(Motion.foot, 170);
    motion(Motion.foot, 200);
    expect(prompts, isEmpty);
  });

  test('AR granted but no exit event: GPS walk-away still prompts (1.1.17 bug)', () {
    driveIn(100);
    motion(Motion.vehicle, 95);
    stopOnLot(100, 12);
    motion(Motion.vehicle, 125);
    feed(fix(east: 1, north: 30, tSec: 140, speed: 1.3));
    expect(prompts, isEmpty);
    feed(fix(east: 1, north: 40, tSec: 147, speed: 1.3));
    expect(prompts.single.lot.lotNumber, 'A1');
  });

  test('parked on the lot for two minutes prompts without an exit signal', () {
    driveIn(100);
    motion(Motion.vehicle, 99);
    stopOnLot(100, 110);
    expect(prompts, isEmpty);
    stopOnLot(211, 12);
    expect(prompts.single.lot.lotNumber, 'A1');
  });
}
