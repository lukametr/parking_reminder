# Project map — Parking Reminder+

**What:** Tbilisi zonal parking helper — detect stop on paid lot, offer MSDA app, remind to stop billing after leave. Per-minute billing (no 55-min ticket timer).

**Package:** `com.lukacode.sosapp` · **Branch:** `ios-codemagic` · **Version:** 1.1.17+23

## Stack

- Flutter (Dart) UI + Firebase (Firestore parkings, Crashlytics, Remote Config, **Analytics/GA4**)
- Android FGS (type location): `ParkingMonitorService` + Fused Location (adaptive) + Activity Recognition transitions (no geofences)
- AdMob: **banner only** (`google_mobile_ads`)

## Important paths

- `lib/screens/splash_screen.dart` — home, SOS, სერვისები, banner ad, parking prompt UI
- `lib/screens/nearby_places_screen.dart` — all 7 service categories on one OSM map (`flutter_map`)
- `lib/services/nearby_places_service.dart` — Overpass + Nominatim search, 2.5/5/10 km ladder; `lib/models/nearby_category.dart` — category tags/colors
- `lib/utils/external_maps.dart` — directions hand-off: `google.navigation:` → `geo:` → browser Google Maps
- `lib/services/app_analytics.dart` — GA4 facade (Android on; iOS off until later)
- `docs/ANALYTICS.md` — events, dashboards, measurement limits
- `lib/config/ad_config.dart` — banner unit IDs
- `lib/utils/stay_detector.dart`, `leave_detector.dart`, `detection_config.dart` — Dart mirrors of native detectors
- `lib/widgets/monitor_health_card.dart` — Battery Saver / permissions / OEM status card
- `lib/services/ads_bootstrap.dart` — WebView warm-up → MobileAds init → banner (old-WebView deadlock guard)
- `lib/utils/lot_prompt_policy.dart` — decline cooldown / same-lot silence
- `lib/utils/location_disclosure_gate.dart` — Play disclosure before location
- `lib/services/parking_session_tracker.dart` — mirrors native session, reacts to native `left`
- `android/.../location/ParkingMonitorService.kt` — FGS wiring (fixes → FixFilter → Stay/LeaveDetector, GPS mode, prompts)
- `android/.../location/StayDetector.kt` / `LeaveDetector.kt` / `GpsModePolicy.kt` / `FixFilter.kt` — pure logic, JVM unit-tested
- `android/.../location/DetectionModels.kt` — thresholds (`EXIT_BUFFER_METERS = 200`, dwell 10 s, match 8 m)
- `android/.../location/ParkingNotifier.kt` — lock-screen FSI + wake channel + beep
- `android/.../location/LotPromptPolicy.kt` — decline 10 min / ignored 5 min / same-lot silence
- `android/.../location/LotIndex.kt` — nearest lot ≤ ~8 m

## Run / test / build

```bash
flutter test
flutter analyze lib test --no-fatal-infos
(cd android && ./gradlew :app:testDebugUnitTest :app:lintDebug)
flutter build appbundle --release
```

Signed release needs `android/key.properties` + upload keystore (gitignored).
