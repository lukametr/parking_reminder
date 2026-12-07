import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Maps/Places credentials for REST calls (Places search, Directions).
///
/// The key comes from `--dart-define=MAPS_API_KEY=...` when given, otherwise from the
/// Android manifest meta-data that Gradle fills from `MAPS_API_KEY` (env or gitignored
/// `android/local.properties`). Release builds made without `--dart-define` therefore
/// still get the same key the map SDK uses. Do not put the key in git-tracked source.
class MapsConfig {
  static const String dartDefineKey = String.fromEnvironment('MAPS_API_KEY');
  static const MethodChannel _channel =
      MethodChannel('com.lukacode.sosapp/maps_config');

  static MapsCredentials? _cached;

  static Future<MapsCredentials> load() async {
    final MapsCredentials? cached = _cached;
    if (cached != null) return cached;

    String nativeKey = '';
    String packageName = '';
    String certSha1 = '';
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final Map<Object?, Object?>? raw =
            await _channel.invokeMapMethod<Object?, Object?>('getMapsConfig');
        nativeKey = (raw?['apiKey'] as String?)?.trim() ?? '';
        packageName = (raw?['packageName'] as String?) ?? '';
        certSha1 = (raw?['certSha1'] as String?) ?? '';
      } catch (e) {
        debugPrint('maps config channel failed: $e');
      }
    }

    final MapsCredentials creds = MapsCredentials(
      apiKey: dartDefineKey.isNotEmpty ? dartDefineKey : nativeKey,
      androidPackage: packageName,
      androidCertSha1: certSha1,
    );
    _cached = creds;
    return creds;
  }
}

class MapsCredentials {
  const MapsCredentials({
    required this.apiKey,
    this.androidPackage = '',
    this.androidCertSha1 = '',
  });

  final String apiKey;
  final String androidPackage;
  final String androidCertSha1;

  bool get isConfigured => apiKey.isNotEmpty;

  /// Headers that let an Android-app-restricted key authorize REST calls.
  Map<String, String> get requestHeaders => <String, String>{
        'X-Goog-Api-Key': apiKey,
        if (androidPackage.isNotEmpty) 'X-Android-Package': androidPackage,
        if (androidCertSha1.isNotEmpty) 'X-Android-Cert': androidCertSha1,
      };
}
