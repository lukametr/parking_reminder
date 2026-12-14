import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/models/parking_lot.dart';
import 'package:parking_reminder/utils/detection_config.dart';
import 'package:parking_reminder/utils/lot_index.dart';
import 'package:parking_reminder/utils/stay_detector.dart';

import 'support/test_geo.dart';

/// Same scenarios as native StayDetectorTest.kt.
/// LM 2026-12-14: prompt with the lot number ~10 s after the car stops on a lot.
void main() {
  late StayDetector d;
  late List<(double, StayPrompt)> prompts;

  setUp(() {
    d = StayDetector(LotIndex(<ParkingLot>[
      lot('A1', 0),
      lot('B2', 6),
      lot('FAR', 500),
    ]));
    prompts = <(double, StayPrompt)>[];
  });

  void feed(Fix f) {
    final StayPrompt? p = d.onFix(f);
    if (p != null) {
      prompts.add((f.time.difference(t0).inMilliseconds / 1000.0, p));
    }
  }

  void motion(Motion m, double tSec, {bool exit = false}) {
    final StayPrompt? p = d.onMotion(m, exitTransition: exit, now: ts(tSec));
    if (p != null) prompts.add((tSec, p));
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

  test('car stops on a lot -> prompt with lot number ~10 s later, no exit needed',
      () {
    driveIn(100);
    stopOnLot(100, 15);
    final (double at, StayPrompt p) = prompts.single;
    expect(p.lot.lotNumber, 'A1');
    expect(at - 100, inInclusiveRange(10, 13));
  });

  test('AR never reports leaving the car -> still prompts (1.1.17 bug)', () {
    driveIn(100);
    motion(Motion.vehicle, 99);
    stopOnLot(100, 5);
    motion(Motion.vehicle, 106);
    stopOnLot(108, 6);
    expect(prompts, hasLength(1));
  });

  test('one prompt per stop even if the car stays longer', () {
    driveIn(100);
    stopOnLot(100, 300);
    expect(prompts, hasLength(1));
  });

  test('stop shorter than dwell -> no prompt', () {
    driveIn(100);
    stopOnLot(100, 6);
    feed(fix(east: 30, north: -4, tSec: 110, speed: 8));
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
    expect(prompts, isEmpty);
  });

  test('jitter between adjacent lots and a short dropout keep the dwell', () {
    driveIn(100);
    const List<double> xs = <double>[1, 4, 1.5, 30, 2, 0.5, 3.5];
    for (int i = 0; i < xs.length; i++) {
      feed(fix(east: xs[i], north: -3, tSec: 100.0 + i * 2, speed: 0.3));
    }
    expect(prompts.single.$2.lot.lotNumber, 'A1');
  });

  test('searching for a spot for several minutes still prompts', () {
    driveIn(100);
    for (double t = 100; t < 460; t += 3) {
      feed(fix(east: 1 - (460 - t) * 2, north: -4, tSec: t, speed: 2));
    }
    stopOnLot(460, 12);
    expect(prompts, hasLength(1));
  });
}
