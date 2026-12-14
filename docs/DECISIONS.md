# Decisions — Parking Reminder+

Package: `com.lukacode.sosapp` only (never TinDoger).

## Ads (2026-11-15)

- **Banner only:** `ca-app-pub-8872582533953072/5359269234` (Standard Banner `main-banner`).
- **Removed / disabled:** Interstitial (`…/1616568991`), App Open, Rewarded — no full-screen ad when opening სერვისები / Resources.
- Small banners at bottom/top of screens are OK.
- Keep `com.google.android.gms.permission.AD_ID`.
- App ID: `ca-app-pub-8872582533953072~4948596381`.

## Parking dwell (2026-11-15)

- Count as a parking stop only after **~10 seconds** stationary on a lot (was ≥5s).
- Purpose: traffic jams, slow crawling, and brief stops must **not** count as parking.
- Do **not** show stay/offer prompt when just driving/passing by.
- Nearest lot only, max **~5–8 m** (never widen to 15–40 m).
- Prompt UI on screen (overlay / FSI), not click-only notification.
- Decline → **10-minute** global suppress + no same-lot re-prompt until leave.
- Billed per minute; **no** 55-minute ticket reminder.
- After accept: show lot number + open MSDA (`ge.msda.parking`); remind to turn off after leaving.

## Leave / exit distance (2026-11-27)

- Leave-parking reminder when GPS is ≈ **200 m** from the parked point (was ≈80 m).
- Native: `ParkingMonitorService.EXIT_BUFFER_METERS = 200.0`.
- Dart mirror: `DetectionConfig.exitBufferMeters = 200` (see 2026-12-08: driving away required).
- Unchanged: 10s dwell, 5–8 m nearest-lot match, decline cooldown, lock-screen FSI/beep.

## Lock-screen parking alert (2026-11-18)

- Field bug: stay/offer only appeared with screen **on**; screen **off/locked** → nothing.
- Root cause: prompt was effectively Flutter-overlay / heads-up dependent; heads-up needs an interactive screen, and FSI/sound were not strong enough for lock/doze.
- Fix: dedicated native channel `parking_alerts_wake_v21` at **IMPORTANCE_HIGH** with `res/raw/notification_beep.mp3`, `CATEGORY_ALARM`, `setFullScreenIntent` when screen off **or** keyguard locked **or** app backgrounded, short `PARTIAL_WAKE_LOCK`, Android 13+ notification + API 34 FSI checks, one-time battery-optimization prompt.
- Unlocked overlay + accept/decline + 10s dwell + 5–8 m nearest lot: **unchanged**.

## Analytics / GA4 (2026-11-29)

- **Android now**, iOS later: same Dart facade (`AppAnalytics`); collection enabled only on Android.
- **Balanced** custom events for parking lifecycle, disclosure/permissions, ads, SOS/services, session engagement.
- **No personal data** in params: no GPS, phones, emails, lot numbers (counts/flags/keys only).
- Active users + engagement time: use GA4 automatic reports; custom `app_backgrounded.engagement_ms` supplements (`app_background` is reserved by Firebase and was rejected; renamed 2026-12-08).
- **Uninstalls:** not measurable as an in-app GA4 event; use Play Console + retention/churn proxies.
- Dependency: `firebase_analytics` (^11.4.5). Docs: `docs/ANALYTICS.md`.
- Context7 docs MCP was unavailable (auth declined); used FlutterFire 11.x APIs from the installed package.

## Version / Play

- Production line branch: `ios-codemagic` (not `main` — divergent history).
- Current release target: **1.1.17+23**, targetSdk **36** (was 1.1.16+22).
- Analytics PR bases on latest product tip (`cursor/leave-exit-200m-2403` / 1.1.16+22).

## Audit fixes — behavior decisions (2026-12-08, LM, verbatim)

- Leave reminder: fire only when the app detects driving away (activity recognition IN_VEHICLE and/or sustained speed) AND distance from the lot > 200 m. Walking 200 m must not trigger it.
- Traffic/red light: require exiting the vehicle (activity transition IN_VEHICLE exit / ON_FOOT) plus the 10 s dwell; add a cooldown after an ignored prompt.
- GPS: adaptive mode (frequent while driving, sparse while stationary) plus filtering of bad-accuracy fixes; treat missing speed as unknown, not 0.

Implementation notes / assumptions (2026-12-08):

- Native FGS is the single source of truth for stay prompts, the session and the leave reminder; Dart only mirrors (`lib/utils/stay_detector.dart`, `leave_detector.dart`).
- Ignored-prompt cooldown: **5 min** (decline stays 10 min). Without Activity Recognition (or AR silent > 10 min) the exit signal falls back to walking ≥ 25 m away from the stop.
- Fixes are rejected when stale (> 20 s), mock, without/zero accuracy, replayed, or implying > 70 m/s; missing speed is derived from consecutive fixes when possible, otherwise unknown.
- GPS: FAST = high accuracy 3 s; SPARSE = balanced 30 s after 2 min still.
- Battery/OEM: home-screen status card (Georgian) lists blocking settings with a button to each system screen; FSI and battery-optimization screens open automatically once each.
- Ads: Mobile Ads starts after the first frame, after WebView is initialized on the UI thread; no ads if WebView is unavailable (Android 8 white-screen deadlock).
- No version bump and no Play upload for this work.

## Maps open fix (2026-12-08)

- Field bug: services maps showed only an error / blank screen; routes did nothing.
- Root causes: Places `searchNearby` sent `locationBias` (needs `locationRestriction` → HTTP 400) and omitted `places.id` from the field mask (every result threw); empty `{}` result threw; any error replaced the whole map; the Android-restricted key is rejected for Dart REST calls without Android headers (`403 API_KEY_ANDROID_APP_BLOCKED`, seen in PR #6); no external Maps hand-off. (Shipped 1.1.16 AAB does contain the key; empty key only affects builds made without `--dart-define`.)
- Fix: map always visible (Tbilisi fallback, 15 s location timeout, last-known), non-blocking notice; key read from manifest at runtime + `X-Android-Package`/`X-Android-Cert`; route buttons draw in-app when Directions answers, else open Google Maps → `geo:` app → browser; `<queries>` for Maps/geo/navigation/tel.
- Superseded the same day by "services map = OSM" below (Google map screen removed).

- Live check (2026-12-08): Play public version **1.1.14** (Google Maps + Places). OSM/flutter_map (PR #6, 1.1.13/vc19) was live Nov 7–15 and was dropped when 1.1.14 branched from `ios-codemagic` without PR #6. Open decision: keep Google (needs Cloud key config) or restore OSM.

## 2026-12-08: services map = OSM

- **Decision (LM):** services map = **OpenStreetMap** — Overpass (mirror `maps.mail.ru`) + Nominatim fallback, `flutter_map` tiles, radius **2.5 → 5 → 10 km** (max 10 km, stop at ≥5 results). No Google Maps SDK / Places / Maps key in the app.
- Ported PR #6 `NearbyPlacesScreen` onto the 1.1.16 line (it was lost when 1.1.14 branched from `ios-codemagic` without PR #6).
- Kept from PR #13: `ExternalMaps` navigation fallback (Google Maps `google.navigation:` → `geo:` app → browser Google Maps), `<queries>`, map always visible with status cards over it.
- Removed: `google_maps_flutter`, Places/Directions REST, `MapsConfig`, manifest `com.google.android.geo.API_KEY`, iOS `GMSApiKey`.

## Release 1.1.17+23 (2026-12-08)

- Scope: audit fixes (PR #14 line) + OSM services map (PR #13), base `ios-codemagic`. Production target **1.1.17+23**.
- Emulator release test found and fixed:
  - Accepting the stay prompt on a PIN-locked phone opened MSDA hidden behind the keyguard (user saw only the lock screen). Now the PIN/fingerprint prompt is requested first (`unlockDevice`, 60 s timeout) and MSDA opens after unlock; if the user cancels, MSDA still opens behind the keyguard as before.
  - Android 8.0 (API 26): the stay/leave alert never woke the screen or showed over the lock screen (only a notification on a dark lock screen) — `setShowWhenLocked`/`setTurnScreenOn` exist only on 8.1+. Now 8.0 uses the window flags and a 10 s screen wake lock when the full-screen alert fires.
  - GA4 `app_background` is a Firebase-reserved event name and was rejected on every minimize → renamed `app_backgrounded`.
- Known platform behaviour (no change): Android 8.0 pauses GPS for all apps in forced deep Doze; real driving ends Doze (motion), then the leave reminder fires within seconds. The services map can show Google's "location accuracy" dialog twice (geolocator) when Google Location Accuracy is off; declining still shows the map.
- Known platform behaviour (no change): after a reboot with a PIN, monitoring starts only after the first unlock (Android direct boot withholds `BOOT_COMPLETED`).

## 2026-12-14: 1.1.18 — stay prompt never fired after 1.1.17

- Field report (LM): after updating to 1.1.17 no parking prompt appears at all.
- Causes (1.1.17 audit line):
  - The "left the vehicle" step trusted Activity Recognition. When AR was granted and sending any event, the GPS walk-away fallback was off; AR often keeps reporting IN_VEHICLE or sends no exit/ON_FOOT for minutes (the same AR problem 1.1.16 had removed), so the 15-min candidate expired with no prompt.
  - After 2 min still, GPS dropped to BALANCED_POWER 30 s: network fixes have no speed and > 20 m accuracy, and speed was derived only across ≤ 15 s gaps, so driving off was often not seen (no stay dwell, no leave reminder, phone stuck in that mode until an AR event).
  - Stay detection was switched off for the whole session, so one missed leave reminder silenced every later prompt.
- Fix (1.1.18+24), per LM 2026-12-14 ("the notification must come with the lot number within 10 s of the car stopping on the lot"):
  - No "left the vehicle" wait: drive → stopped ≥ 10 s on a lot → prompt with the lot number at once (one per stop; decline/ignore cooldowns unchanged). Red lights next to a lot can now prompt; accepted trade-off.
  - Still-mode GPS = HIGH_ACCURACY every 10 s (min 5 s); derived speed across gaps ≤ 60 s.
  - Driving-before-stop window 3 → 10 min (searching for a spot); stay accuracy limit 20 → 30 m.
  - Stay detection keeps running during a session; a new stop > 200 m from the session point closes the old session (leave reminder) and prompts for the new lot.
  - Gradle versionCode/versionName are hard-coded in android/app/build.gradle.kts: bump them together with pubspec.
