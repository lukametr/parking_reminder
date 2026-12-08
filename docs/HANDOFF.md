# Handoff

## Current goal

Services map works for users: OSM map (PR #6 port) + external Google Maps navigation fallback. Branch `cursor/maps-open-fix-6d28` (PR #13), base `cursor/firebase-ga4-analytics-f459`.

## Done

- Live Play was 1.1.14 with Google Maps/Places (Places 400/403 → whole map replaced by error text).
- Ported PR #6 `NearbyPlacesScreen` / `NearbyPlacesService` / `NearbyCategory` (OSM, 2.5/5/10 km, max 10 km).
- Navigation uses `ExternalMaps` (google.navigation → geo → browser); `<queries>` for Maps/geo/navigation/https/tel.
- Removed Google Maps SDK, Places, Maps key plumbing (Android + iOS).
- Verified on Android 15 and Android 8 emulators.

## Next

- Bump version (1.1.17+23) when releasing; no Play upload done.
- PR #6 can be closed as superseded once PR #13 merges.
- API 26 emulator screenshots: check real Android 8 device rendering if reports come in.

## Files touched

- `lib/screens/nearby_places_screen.dart`, `lib/services/nearby_places_service.dart`, `lib/models/nearby_category.dart`, `lib/utils/external_maps.dart`, `lib/screens/splash_screen.dart`
- removed `lib/screens/*_map_screen.dart`, `lib/config/maps_config.dart`, `MapsConfigChannel.kt`, `android/maps.properties.example`
- `android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle.kts`, `ios/Runner/AppDelegate.swift`, `ios/Runner/Info.plist`, `pubspec.yaml`, `pubspec.lock`, `README.md`
- `test/nearby_places_service_test.dart`, `test/external_maps_test.dart`
- `docs/DECISIONS.md`, `docs/HANDOFF.md`, `docs/PROJECT_MAP.md`
