# Handoff

## Current goal

Release **1.1.17+23** for Google Play Production. Branch `cursor/release-1-1-17-be52` = audit fixes (PR #14 on #11 on #10) + OSM services map (PR #13), base `ios-codemagic`.

## Done

- Audit fixes: native StayDetector (drive → 10 s dwell → vehicle exit), LeaveDetector (driving + > 200 m), adaptive GPS, FixFilter; native owns session + leave notification; Health card for Battery Saver / OEM; Android 8 AdMob/WebView startup deadlock fix.
- Services map: OSM `NearbyPlacesScreen` (Overpass + Nominatim, 2.5/5/10 km) + `ExternalMaps` navigation fallback; Google Maps SDK / Places / Maps key removed.
- Merged #13 into the audit line (conflicts: imports in `splash_screen.dart`, DECISIONS/HANDOFF docs).

## Next

- Play upload of the 1.1.17 AAB (separate worker).
- On-device: AR transitions in a real car, OEM killers (Xiaomi/Samsung/Huawei), FSI on a locked real phone, a real old phone with outdated WebView.

## Files touched

- `docs/*`, `lib/screens/splash_screen.dart` (merge), `android/app/build.gradle.kts`, `pubspec.yaml` (version)
