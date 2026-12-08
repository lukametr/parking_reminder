/// Mirror of native `DetectionConfig.kt`. Native FGS is authoritative; keep in sync.
abstract final class DetectionConfig {
  static const double matchRadiusM = 8;
  static const double holdRadiusM = 12;
  static const double clusterRadiusM = 15;
  static const double stayMaxAccuracyM = 20;
  static const double leaveMaxAccuracyM = 50;
  static const double stopSpeedMps = 2.8;
  static const double driveSpeedMps = 5;
  static const Duration dwell = Duration(seconds: 10);
  static const Duration maxMiss = Duration(seconds: 6);
  static const Duration candidateTtl = Duration(minutes: 15);
  static const Duration exitLead = Duration(seconds: 30);
  static const Duration drivingBeforeStop = Duration(minutes: 3);
  static const double walkAwayM = 25;
  static const double walkMaxSpeedMps = 2.5;
  static const Duration arSilentFallback = Duration(minutes: 10);
  static const double exitBufferMeters = 200;
  static const double driveStartMaxM = 300;
  static const Duration driveStartLookback = Duration(minutes: 5);
}

enum Motion { vehicle, foot, still, bicycle, unknown }

/// One location sample. Null [accuracyM] / [speedMps] = not reported
/// (null speed is "unknown", never "stopped").
class Fix {
  const Fix({
    required this.lat,
    required this.lng,
    required this.accuracyM,
    required this.speedMps,
    required this.time,
  });

  final double lat;
  final double lng;
  final double? accuracyM;
  final double? speedMps;
  final DateTime time;
}
