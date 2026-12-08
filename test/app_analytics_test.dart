import 'package:flutter_test/flutter_test.dart';
import 'package:parking_reminder/services/app_analytics.dart';

void main() {
  test('event names are GA4-safe length and snake_case', () {
    const List<String> names = <String>[
      AnalyticsEvents.appOpen,
      AnalyticsEvents.appForeground,
      AnalyticsEvents.appBackground,
      AnalyticsEvents.appMinimized,
      AnalyticsEvents.appTerminated,
      AnalyticsEvents.disclosureShown,
      AnalyticsEvents.disclosureAccepted,
      AnalyticsEvents.disclosureDeclined,
      AnalyticsEvents.permissionResult,
      AnalyticsEvents.monitorStarted,
      AnalyticsEvents.monitorStartFailed,
      AnalyticsEvents.parkingPromptShown,
      AnalyticsEvents.parkingPromptAccepted,
      AnalyticsEvents.parkingPromptDeclined,
      AnalyticsEvents.parkingSessionStarted,
      AnalyticsEvents.parkingSessionLeft,
      AnalyticsEvents.parkingMsdaOpen,
      AnalyticsEvents.adBanner,
      AnalyticsEvents.sosOpened,
      AnalyticsEvents.sosCall,
      AnalyticsEvents.servicesOpened,
      AnalyticsEvents.serviceTapped,
    ];

    // firebase_analytics throws for these at runtime (FirebaseAnalytics.Event).
    const Set<String> reserved = <String>{
      'ad_activeview', 'ad_click', 'ad_exposure', 'ad_impression', 'ad_query',
      'ad_reward', 'adunit_exposure', 'app_background', 'app_clear_data',
      'app_exception', 'app_open', 'app_remove', 'app_store_refund',
      'app_store_subscription_cancel', 'app_store_subscription_convert',
      'app_store_subscription_renew', 'app_uninstall', 'app_update',
      'app_upgrade', 'dynamic_link_app_open', 'dynamic_link_app_update',
      'dynamic_link_first_open', 'error', 'first_open', 'first_visit',
      'in_app_purchase', 'notification_dismiss', 'notification_foreground',
      'notification_open', 'notification_receive', 'os_update',
      'screen_view', 'session_start', 'session_start_with_rollout',
      'user_engagement',
    };

    final RegExp snake = RegExp(r'^[a-z][a-z0-9_]*$');
    for (final String name in names) {
      expect(name.length, lessThanOrEqualTo(40), reason: name);
      expect(snake.hasMatch(name), isTrue, reason: name);
      expect(reserved.contains(name), isFalse, reason: '$name is reserved');
      expect(
        name.startsWith('firebase_') ||
            name.startsWith('google_') ||
            name.startsWith('ga_'),
        isFalse,
        reason: name,
      );
    }
  });

  test('analytics facade is a singleton', () {
    expect(identical(AppAnalytics.instance, AppAnalytics.instance), isTrue);
  });
}
