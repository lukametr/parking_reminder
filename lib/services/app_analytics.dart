import 'dart:async';
import 'dart:io';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/widgets.dart';

/// Product analytics facade over Firebase Analytics / GA4.
///
/// Android is enabled now. iOS keeps the same call sites but collection stays
/// off until iOS Analytics wiring is intentionally turned on later.
///
/// Never send GPS coordinates, phone numbers, emails, or other personal data.
class AppAnalytics with WidgetsBindingObserver {
  AppAnalytics._();
  static final AppAnalytics instance = AppAnalytics._();

  FirebaseAnalytics? _analytics;
  bool _ready = false;
  DateTime? _foregroundSince;
  int _sessionEngagementMs = 0;

  bool get isEnabled => _ready && Platform.isAndroid;

  /// Call once after [Firebase.initializeApp].
  Future<void> initialize() async {
    if (_ready) return;
    try {
      final FirebaseAnalytics analytics = FirebaseAnalytics.instance;
      // Structure supports iOS later; collection is Android-only for this scope.
      await analytics.setAnalyticsCollectionEnabled(Platform.isAndroid);
      if (Platform.isAndroid) {
        await analytics.setSessionTimeoutDuration(const Duration(minutes: 30));
      }
      _analytics = analytics;
      _ready = true;
      WidgetsBinding.instance.addObserver(this);
      _foregroundSince = DateTime.now();
      if (isEnabled) {
        // Standard GA4 app_open + a light custom marker for funnel dashboards.
        await analytics.logAppOpen(
          parameters: <String, Object>{'source': 'cold_start'},
        );
        await logEvent(AnalyticsEvents.appOpen, <String, Object>{
          'source': 'cold_start',
        });
      }
    } catch (e) {
      debugPrint('AppAnalytics init failed: $e');
      _ready = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_ready) return;
    switch (state) {
      case AppLifecycleState.resumed:
        // Shade/dialog/permission prompts go inactive -> resumed without
        // leaving the screen; that is not a new foreground.
        if (_foregroundSince != null) return;
        _foregroundSince = DateTime.now();
        unawaited(logEvent(AnalyticsEvents.appForeground));
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _flushEngagement(reason: state.name);
    }
  }

  void _flushEngagement({required String reason}) {
    final DateTime? started = _foregroundSince;
    if (started == null) return;
    final int ms = DateTime.now().difference(started).inMilliseconds;
    _foregroundSince = null;
    if (ms <= 0) return;
    _sessionEngagementMs += ms;
    unawaited(
      logEvent(AnalyticsEvents.appBackground, <String, Object>{
        'engagement_ms': ms,
        'session_engagement_ms': _sessionEngagementMs,
        'reason': _sanitize(reason),
      }),
    );
  }

  Future<void> logEvent(
    String name, [
    Map<String, Object>? parameters,
  ]) async {
    if (!isEnabled) return;
    final FirebaseAnalytics? analytics = _analytics;
    if (analytics == null) return;
    try {
      await analytics.logEvent(
        name: name,
        parameters: parameters == null ? null : _sanitizeParams(parameters),
      );
    } catch (e) {
      debugPrint('AppAnalytics logEvent($name) failed: $e');
    }
  }

  Future<void> setUserProperty(String name, String? value) async {
    if (!isEnabled) return;
    try {
      await _analytics?.setUserProperty(
        name: name,
        value: value == null ? null : _sanitize(value),
      );
    } catch (e) {
      debugPrint('AppAnalytics setUserProperty($name) failed: $e');
    }
  }

  // --- Product helpers (no PII / no GPS) ---

  Future<void> disclosureShown() =>
      logEvent(AnalyticsEvents.disclosureShown);

  Future<void> disclosureResult({required bool accepted}) => logEvent(
        accepted
            ? AnalyticsEvents.disclosureAccepted
            : AnalyticsEvents.disclosureDeclined,
      );

  Future<void> permissionResult({
    required String permission,
    required String status,
  }) =>
      logEvent(AnalyticsEvents.permissionResult, <String, Object>{
        'permission': _sanitize(permission),
        'status': _sanitize(status),
      });

  Future<void> monitorStarted({required bool ok}) => logEvent(
        ok ? AnalyticsEvents.monitorStarted : AnalyticsEvents.monitorStartFailed,
      );

  Future<void> parkingPromptShown({required int lotOptionCount}) =>
      logEvent(AnalyticsEvents.parkingPromptShown, <String, Object>{
        'lot_option_count': lotOptionCount,
      });

  Future<void> parkingPromptAccepted({required bool multiLot}) =>
      logEvent(AnalyticsEvents.parkingPromptAccepted, <String, Object>{
        'multi_lot': multiLot ? 1 : 0,
      });

  Future<void> parkingPromptDeclined() =>
      logEvent(AnalyticsEvents.parkingPromptDeclined);

  Future<void> parkingSessionStarted() =>
      logEvent(AnalyticsEvents.parkingSessionStarted);

  Future<void> parkingSessionLeft() =>
      logEvent(AnalyticsEvents.parkingSessionLeft);

  Future<void> parkingMsdaOpen({required String outcome}) =>
      logEvent(AnalyticsEvents.parkingMsdaOpen, <String, Object>{
        'outcome': _sanitize(outcome), // app | store | failed
      });

  Future<void> adBanner({required String outcome, String? errorCode}) {
    final Map<String, Object> params = <String, Object>{
      'outcome': _sanitize(outcome), // loaded | failed | impression | clicked
    };
    if (errorCode != null && errorCode.isNotEmpty) {
      params['error_code'] = _sanitize(errorCode);
    }
    return logEvent(AnalyticsEvents.adBanner, params);
  }

  Future<void> sosOpened() => logEvent(AnalyticsEvents.sosOpened);

  Future<void> sosCall({required String target}) =>
      logEvent(AnalyticsEvents.sosCall, <String, Object>{
        'target': _sanitize(target), // emergency | insurance
      });

  Future<void> servicesOpened() => logEvent(AnalyticsEvents.servicesOpened);

  Future<void> serviceTapped({required String serviceKey}) =>
      logEvent(AnalyticsEvents.serviceTapped, <String, Object>{
        'service_key': _sanitize(serviceKey),
      });

  Future<void> appMinimized() => logEvent(AnalyticsEvents.appMinimized);

  Future<void> appTerminated() => logEvent(AnalyticsEvents.appTerminated);

  Map<String, Object> _sanitizeParams(Map<String, Object> input) {
    final Map<String, Object> out = <String, Object>{};
    for (final MapEntry<String, Object> e in input.entries) {
      final Object v = e.value;
      // GA4 / FlutterFire accept String or num only (not bool).
      if (v is num) {
        out[e.key] = v;
      } else if (v is bool) {
        out[e.key] = v ? 1 : 0;
      } else {
        out[e.key] = _sanitize(v.toString());
      }
    }
    return out;
  }

  /// GA4 event/param string limits: keep short, ASCII-ish, no PII payloads.
  String _sanitize(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.length <= 36) return trimmed;
    return trimmed.substring(0, 36);
  }
}

/// Central event names — keep in sync with docs/ANALYTICS.md.
abstract final class AnalyticsEvents {
  static const String appOpen = 'app_open_custom';
  static const String appForeground = 'app_foreground';
  static const String appBackground = 'app_backgrounded';
  static const String appMinimized = 'app_minimized';
  static const String appTerminated = 'app_terminated';

  static const String disclosureShown = 'disclosure_shown';
  static const String disclosureAccepted = 'disclosure_accepted';
  static const String disclosureDeclined = 'disclosure_declined';
  static const String permissionResult = 'permission_result';
  static const String monitorStarted = 'monitor_started';
  static const String monitorStartFailed = 'monitor_start_failed';

  static const String parkingPromptShown = 'parking_prompt_shown';
  static const String parkingPromptAccepted = 'parking_prompt_accepted';
  static const String parkingPromptDeclined = 'parking_prompt_declined';
  static const String parkingSessionStarted = 'parking_session_started';
  static const String parkingSessionLeft = 'parking_session_left';
  static const String parkingMsdaOpen = 'parking_msda_open';

  static const String adBanner = 'ad_banner';

  static const String sosOpened = 'sos_opened';
  static const String sosCall = 'sos_call';
  static const String servicesOpened = 'services_opened';
  static const String serviceTapped = 'service_tapped';
}
