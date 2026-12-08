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
- Active users + engagement time: use GA4 automatic reports; custom `app_background.engagement_ms` supplements.
- **Uninstalls:** not measurable as an in-app GA4 event; use Play Console + retention/churn proxies.
- Dependency: `firebase_analytics` (^11.4.5). Docs: `docs/ANALYTICS.md`.
- Context7 docs MCP was unavailable (auth declined); used FlutterFire 11.x APIs from the installed package.

## Version / Play

- Production line branch: `ios-codemagic` (not `main` — divergent history).
- Current release target: **1.1.16+22**, targetSdk **36**.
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
