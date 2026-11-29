# Handoff

## Current goal

Ship Firebase Analytics / GA4 instrumentation (Android) for product metrics and key funnels.

## Done

- Added `firebase_analytics` + `lib/services/app_analytics.dart` (Android collection; iOS structured but off).
- Instrumented disclosure/permissions, parking prompt/session/MSDA, banner ads, SOS/services, minimize/terminate, foreground engagement.
- Docs: `docs/ANALYTICS.md` (events, dashboards, measurement limits).
- Updated `docs/DECISIONS.md`, `docs/PROJECT_MAP.md`.

## Next

- Merge leave/exit 200m + this analytics PR into `ios-codemagic` when reviewed.
- Enable Firebase Analytics DebugView on a device build; mark key events as conversions in GA4 if desired.
- Later: flip iOS collection when iOS Analytics is ready (`GoogleService-Info.plist` + gate change only).
- True uninstall counts → Play Console (not GA4).

## Files touched

- `pubspec.yaml`, `pubspec.lock`
- `lib/services/app_analytics.dart`
- `lib/main.dart`, `lib/screens/splash_screen.dart`, `lib/utils/location_disclosure_gate.dart`
- `android/app/src/main/AndroidManifest.xml`, `android/app/proguard-rules.pro`
- `docs/ANALYTICS.md`, `docs/DECISIONS.md`, `docs/HANDOFF.md`, `docs/PROJECT_MAP.md`
- `test/app_analytics_test.dart`
