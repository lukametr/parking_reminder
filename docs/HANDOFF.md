# Handoff

## Current goal

Audit fixes (all findings) + LM reports: wrong lot on old phones, Battery Saver/OEM power saving, Android 8 white screen. Branch `cursor/audit-fixes-c8cc`, stacked on PR #11.

## Done

- Native detectors: StayDetector (drive → 10 s dwell → vehicle exit), LeaveDetector (driving + > 200 m), GpsModePolicy (adaptive), FixFilter (stale/mock/no-accuracy/jump, derived speed). Kotlin unit tests (47) + Dart mirrors/tests (40).
- Native owns session + leave notification; Dart mirrors; Firestore lots cached 24 h.
- Health card for Battery Saver / permissions / OEM autostart / FSI.
- Android 8: AdMob/WebView startup deadlock fixed (WebView warm-up on UI thread, then MobileAds, then banner).
- Emulator checks: API 34 Battery Saver + screen off + deep Doze (prompt + leave fired, killed process restarted as location FGS); API 26 renders, monitors, matches the right lot.

## Next

- On-device: AR transitions in a real car (red light vs parking), OEM killers (Xiaomi/Samsung/Huawei), FSI on locked phones, a real old phone with outdated WebView.
- Release when approved (no version bump in this branch).

## Files touched

- `android/app/src/main/kotlin/com/lukacode/sosapp/**`, `android/app/src/test/**`, `android/app/build.gradle.kts`, `AndroidManifest.xml`
- `lib/main.dart`, `lib/screens/splash_screen.dart`, `lib/services/*`, `lib/utils/*`, `lib/widgets/monitor_health_card.dart`, `lib/notifications/overlay_notification.dart`
- `test/*`, `docs/*`
