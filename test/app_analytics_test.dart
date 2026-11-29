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

    final RegExp snake = RegExp(r'^[a-z][a-z0-9_]*$');
    for (final String name in names) {
      expect(name.length, lessThanOrEqualTo(40), reason: name);
      expect(snake.hasMatch(name), isTrue, reason: name);
    }
  });

  test('analytics facade is a singleton', () {
    expect(identical(AppAnalytics.instance, AppAnalytics.instance), isTrue);
  });
}
