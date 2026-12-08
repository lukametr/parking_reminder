import 'lot_index.dart';

/// Mirror of native `LotPromptPolicy.kt` (the FGS is authoritative):
/// decline → 10-minute global cooldown; ignored prompt → 5-minute cooldown;
/// either way the same lot stays silent until the user leaves it.
/// The 10s dwell and "left the vehicle" rule live in `StayDetector`.
class LotPromptPolicy {
  LotPromptPolicy({
    this.globalCooldown = const Duration(minutes: 10),
    this.ignoredCooldown = const Duration(minutes: 5),
    this.leaveMeters = 50,
  });

  final Duration globalCooldown;
  final Duration ignoredCooldown;
  final double leaveMeters;

  DateTime? suppressUntil;
  final Set<String> declinedLots = <String>{};
  double? declinedLat;
  double? declinedLng;

  void decline({
    required Iterable<String> lots,
    required double latitude,
    required double longitude,
    DateTime? now,
  }) =>
      _silence(lots, latitude, longitude, globalCooldown, now);

  /// A prompt was shown; until it is answered, treat it like a short decline.
  void notePrompted({
    required Iterable<String> lots,
    required double latitude,
    required double longitude,
    DateTime? now,
  }) =>
      _silence(lots, latitude, longitude, ignoredCooldown, now);

  void _silence(
    Iterable<String> lots,
    double latitude,
    double longitude,
    Duration cooldown,
    DateTime? now,
  ) {
    final DateTime t = now ?? DateTime.now();
    final DateTime until = t.add(cooldown);
    final DateTime? current = suppressUntil;
    if (current == null || until.isAfter(current)) suppressUntil = until;
    declinedLots
      ..clear()
      ..addAll(lots.where((String e) => e.isNotEmpty));
    declinedLat = latitude;
    declinedLng = longitude;
  }

  /// Drop same-lot silence once the user has left those lots / that point.
  void noteFix({
    required List<String> nearbyLots,
    required double latitude,
    required double longitude,
  }) {
    if (declinedLots.isEmpty) return;
    final bool stillAtLot = nearbyLots.any(declinedLots.contains);
    final double dist = (declinedLat == null || declinedLng == null)
        ? double.infinity
        : LotIndex.haversineMeters(
            latitude,
            longitude,
            declinedLat!,
            declinedLng!,
          );
    if (!stillAtLot && dist > leaveMeters) {
      declinedLots.clear();
      declinedLat = null;
      declinedLng = null;
    }
  }

  bool inGlobalCooldown(DateTime now) {
    final DateTime? until = suppressUntil;
    return until != null && now.isBefore(until);
  }

  bool canPrompt({required List<String> lots, DateTime? now}) {
    final DateTime t = now ?? DateTime.now();
    if (lots.isEmpty) return false;
    if (inGlobalCooldown(t)) return false;
    if (lots.any(declinedLots.contains)) return false;
    return true;
  }
}
