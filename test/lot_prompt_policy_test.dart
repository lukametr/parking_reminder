import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/utils/lot_prompt_policy.dart';

void main() {
  final DateTime t0 = DateTime.utc(2026, 1, 1);

  test('decline suppresses every lot for 10 minutes', () {
    final LotPromptPolicy p = LotPromptPolicy();
    p.decline(lots: <String>['A'], latitude: 41.7, longitude: 44.8, now: t0);
    expect(
      p.canPrompt(lots: <String>['B'], now: t0.add(const Duration(minutes: 9))),
      isFalse,
    );
    expect(
      p.canPrompt(lots: <String>['B'], now: t0.add(const Duration(minutes: 11))),
      isTrue,
    );
  });

  test('ignored prompt suppresses every lot for 5 minutes', () {
    final LotPromptPolicy p = LotPromptPolicy();
    p.notePrompted(lots: <String>['A'], latitude: 41.7, longitude: 44.8, now: t0);
    expect(
      p.canPrompt(lots: <String>['B'], now: t0.add(const Duration(minutes: 4))),
      isFalse,
    );
    expect(
      p.canPrompt(lots: <String>['B'], now: t0.add(const Duration(minutes: 6))),
      isTrue,
    );
  });

  test('ignored prompt never shortens a decline cooldown', () {
    final LotPromptPolicy p = LotPromptPolicy();
    p.decline(lots: <String>['A'], latitude: 41.7, longitude: 44.8, now: t0);
    p.notePrompted(lots: <String>['B'], latitude: 41.7, longitude: 44.8, now: t0);
    expect(
      p.canPrompt(lots: <String>['C'], now: t0.add(const Duration(minutes: 7))),
      isFalse,
    );
  });

  test('same lot stays silent after cooldown until user leaves', () {
    final LotPromptPolicy p = LotPromptPolicy();
    p.decline(lots: <String>['A'], latitude: 41.7, longitude: 44.8, now: t0);
    p.noteFix(nearbyLots: <String>['A'], latitude: 41.70001, longitude: 44.80001);
    expect(
      p.canPrompt(lots: <String>['A'], now: t0.add(const Duration(minutes: 11))),
      isFalse,
    );
    // Left the lot (~200 m).
    p.noteFix(nearbyLots: <String>[], latitude: 41.702, longitude: 44.8);
    expect(
      p.canPrompt(lots: <String>['A'], now: t0.add(const Duration(minutes: 12))),
      isTrue,
    );
  });
}
