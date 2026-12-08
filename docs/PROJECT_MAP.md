# Project map — Parking Reminder+

**What:** Tbilisi zonal parking helper — detect stop on paid lot, offer MSDA app, remind to stop billing after leave. Per-minute billing (no 55-min ticket timer).

**Package:** `com.lukacode.sosapp` · **Branch:** `ios-codemagic` · **Version:** 1.1.16+22

## Stack

- Flutter (Dart) UI + Firebase (Firestore parkings, Crashlytics, Remote Config, **Analytics/GA4**)
- Android FGS: `ParkingMonitorService` + Activity Recognition + geofences
- AdMob: **banner only** (`google_mobile_ads`)

## Important paths

- `lib/screens/splash_screen.dart` — home, SOS, სერვისები, banner ad, parking prompt UI
- `lib/screens/nearby_places_screen.dart` — all 7 service categories on one OSM map (`flutter_map`)
- `lib/services/nearby_places_service.dart` — Overpass + Nominatim search, 2.5/5/10 km ladder; `lib/models/nearby_category.dart` — category tags/colors
- `lib/utils/external_maps.dart` — directions hand-off: `google.navigation:` → `geo:` → browser Google Maps
- `lib/services/app_analytics.dart` — GA4 facade (Android on; iOS off until later)
- `docs/ANALYTICS.md` — events, dashboards, measurement limits
- `lib/config/ad_config.dart` — banner unit IDs
- `lib/utils/stationary_detector.dart` — Dart dwell gate (default 10s)
- `lib/utils/lot_prompt_policy.dart` — decline cooldown / same-lot silence
- `lib/utils/location_disclosure_gate.dart` — Play disclosure before location
- `lib/services/parking_session_tracker.dart` — Dart leave buffer (default **200 m**)
- `android/.../location/ParkingMonitorService.kt` — native dwell + prompt; leave `EXIT_BUFFER_METERS = 200`
- `android/.../location/ParkingNotifier.kt` — lock-screen FSI + wake channel + beep
- `android/.../location/LotPromptPolicy.kt` — `DWELL_MS = 10_000`
- `android/.../location/LotIndex.kt` — nearest lot ≤ ~8 m

## Run / test / build

```bash
flutter test
flutter analyze lib test --no-fatal-infos
flutter build appbundle --release
```

Signed release needs `android/key.properties` + upload keystore (gitignored).
