# Firebase Analytics / GA4

**Scope:** Android now. Same Dart call sites work later for iOS; collection is currently `Platform.isAndroid` only.

**Privacy:** No GPS coordinates, phone numbers, emails, names, or device identifiers are logged as event params. Lot numbers are not sent — only counts / boolean flags / coarse keys.

**Context7:** Unavailable for this change (auth declined). Instrumentation follows current FlutterFire `firebase_analytics` 11.x APIs (`logEvent`, `logAppOpen`, `setAnalyticsCollectionEnabled`, `setSessionTimeoutDuration`).

## Automatic GA4 metrics (no custom code)

| Need | What GA4/Firebase provides | Limitation |
| --- | --- | --- |
| Active users (DAU/WAU/MAU) | Yes — Reports → Engagement → Overview / Active users | Needs linked GA4 property; 24–48h delay typical |
| Retention / cohorts | Yes — Retention report | Approximate; not “uninstall day” |
| Daily usage / engagement time | Yes — `user_engagement`, Average engagement time | Session-based; background FGS alone does not count as UI engagement |
| Sessions | Yes — `session_start` | 30 min timeout (also set in app) |
| Crash-free users | Crashlytics (already wired), not Analytics | Separate product |
| Uninstalls | **Not directly available in GA4 for apps** | Use Play Console uninstalls / churn via retention drop-off. App cannot emit an event on uninstall. |

## Custom product events

| Event | When | Params (safe) |
| --- | --- | --- |
| `app_open` (standard) + `app_open_custom` | Cold start after Firebase init | `source=cold_start` |
| `app_foreground` / `app_backgrounded` | Lifecycle | `engagement_ms`, `session_engagement_ms`, `reason` |
| `app_minimized` / `app_terminated` | UI close/minimize | — |
| `disclosure_shown` / `_accepted` / `_declined` | Prominent location disclosure | — |
| `permission_result` | Location / always / notification / activity | `permission`, `status` |
| `monitor_started` / `monitor_start_failed` | Native FGS start | — |
| `parking_prompt_shown` | Stay/offer shown by the native service (counted natively, reported when the UI next runs; includes prompts shown while the app was closed) | `lot_option_count` (always 1) |
| `parking_prompt_accepted` / `_declined` | User choice | `multi_lot` (0/1) on accept |
| `parking_session_started` / `parking_session_left` | Accept stay / leave buffer | — |
| `parking_msda_open` | Open MSDA or Play Store | `outcome=app\|store\|failed` |
| `ad_banner` | Banner load/fail/impression/click | `outcome`, optional `error_code` |
| `sos_opened` / `sos_call` | SOS UI / dial | `target=emergency\|insurance` |
| `services_opened` / `service_tapped` | Services grid | `service_key` (english slug) |

Code: `lib/services/app_analytics.dart`.

## Recommended GA4 Explorations / dashboards

1. **Activation funnel:** `disclosure_shown` → `disclosure_accepted` → `permission_result(location*)` → `monitor_started` → `parking_prompt_shown` → `parking_prompt_accepted` → `parking_session_started` → `parking_msda_open`.
2. **Parking efficacy:** prompt shown → accept vs decline rate; leave reminder rate (`parking_session_left` / `parking_session_started`).
3. **Monetization:** `ad_banner` outcomes (loaded / impression / clicked / failed).
4. **Engagement:** Daily active users + sum of `app_backgrounded.engagement_ms` (custom) alongside GA4 Average engagement time.
5. **Churn proxy:** Retention cohorts week 1/4; Play Console uninstall chart for true uninstalls.

## Debug

- Android: enable DebugView (`adb shell setprop debug.firebase.analytics.app com.lukacode.sosapp`).
- Firebase Console → Analytics → DebugView while a debug build runs.

## iOS later

1. Confirm `GoogleService-Info.plist` + Analytics enabled in Firebase for the iOS app.
2. Flip `setAnalyticsCollectionEnabled` / `isEnabled` to include iOS (or gate on a Remote Config flag).
3. No new call-site rewrite expected — only the platform gate in `AppAnalytics`.


## Foreground sessions

`app_foreground` is logged only after a real background (paused/hidden). `inactive → resumed` (notification shade, permission dialogs) is not a new foreground.
