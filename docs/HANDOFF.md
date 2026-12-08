# Handoff

## Current goal

Release **1.1.17+23** for Google Play Production. Branch `cursor/release-1-1-17-be52` = audit fixes (PR #14 on #11 on #10) + OSM services map (PR #13), base `ios-codemagic`.

## Done

- Audit fixes: native StayDetector (drive → 10 s dwell → vehicle exit), LeaveDetector (driving + > 200 m), adaptive GPS, FixFilter; native owns session + leave notification; Health card for Battery Saver / OEM; Android 8 AdMob/WebView startup deadlock fix.
- Services map: OSM `NearbyPlacesScreen` (Overpass + Nominatim, 2.5/5/10 km) + `ExternalMaps` navigation fallback; Google Maps SDK / Places / Maps key removed.
- Merged #13 into the audit line (conflicts: imports in `splash_screen.dart`, DECISIONS/HANDOFF docs).
- Bugs found in emulator testing and fixed:
  - Accept over a PIN lock now asks for PIN/fingerprint before MSDA (`unlockDevice` method channel → `requestDismissKeyguard`).
  - Android 8.0: alert wakes the screen and shows over the lock screen (window flags + screen wake lock).
  - Analytics `app_background` (Firebase reserved) → `app_backgrounded`.
- Checks: `flutter analyze` clean, `flutter test` 55/55, Kotlin unit tests 47/47, `lintRelease` 0 errors. Full emulator flow on API 34 and API 26 passed (report in the agent store: `docs/release-1.1.17-test-report.md`).
- Signed AAB built from commit `feb0962` with the upload key (SHA-1 `AC:FF:5F:…:8E:4C`), versionCode 23; stored at `docs/releases/ParkingReminder-Plus-1.1.17.aab` in the agent store with mapping, SHA256 and ka/en release notes.

## Next

- Play upload of the 1.1.17 AAB (separate worker).
- On-device: AR transitions in a real car, OEM killers (Xiaomi/Samsung/Huawei), FSI sound on a locked real phone, real MSDA app, a real old phone with outdated WebView.

## Files touched

- `docs/*`, `lib/screens/splash_screen.dart`, `lib/services/parking_monitor.dart`, `lib/services/app_analytics.dart`, `android/app/src/main/kotlin/.../MainActivity.kt`, `.../location/ParkingNotifier.kt`, `test/unlock_device_test.dart`, `test/app_analytics_test.dart`, `android/app/build.gradle.kts`, `pubspec.yaml` (version)

## Open issues

- Android 8 deep Doze pauses GPS until Doze ends (platform); geolocator may show the Google location-accuracy dialog twice on the services map.
