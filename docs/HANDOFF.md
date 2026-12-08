# Handoff

## Current goal

Fix service maps not opening / not visible and add external Maps fallback (branch `cursor/maps-open-fix-6d28`, base `cursor/firebase-ga4-analytics-f459`).

## Done

- `PlacesMapScreen` rewritten: valid Places (New) request, safe parsing, map never replaced by an error, location fallbacks.
- `ExternalMaps` launcher (navigation → geo → browser), manifest `<queries>`.
- Maps key loaded from manifest at runtime (`MapsConfigChannel.kt`) when no `--dart-define`.
- Tests: `test/external_maps_test.dart`, `test/places_parser_test.dart`. Verified on API 35 and API 26 emulators (launch chain).

## Next

- **Decision pending:** live Play is 1.1.14 (Google Maps). PR #6 OSM map (no key) was lost in 1.1.14+. Keep Google (this PR) or port PR #6 OSM screen onto this stack with `ExternalMaps` fallback.

- Confirm on a real device with the production Maps key: Places API (New) enabled; key restrictions allow Android app `com.lukacode.sosapp` with the **Play app-signing** SHA-1; Maps SDK for Android enabled.
- Release builds: keep `MAPS_API_KEY` in `android/local.properties` (no `--dart-define` needed now).
- Directions API (Legacy) may be unavailable for the project; buttons then open Google Maps externally.
- API 26 emulator rendered the whole app white (startup, unrelated to maps) — check on a real Android 8 device.

## Files touched

- `lib/screens/places_map_screen.dart`, `lib/screens/pharmacy_map_screen.dart`
- `lib/config/maps_config.dart`, `lib/utils/external_maps.dart`, `lib/utils/places_parser.dart`
- `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/com/lukacode/sosapp/MainActivity.kt`, `.../MapsConfigChannel.kt`
- `test/external_maps_test.dart`, `test/places_parser_test.dart`
- `docs/DECISIONS.md`, `docs/HANDOFF.md`, `docs/PROJECT_MAP.md`
