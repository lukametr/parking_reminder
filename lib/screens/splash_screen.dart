// lib/screens/splash_screen.dart

import 'dart:async';
import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:android_intent_plus/flag.dart';
import 'package:external_app_launcher/external_app_launcher.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:parking_reminder/config/ad_config.dart';
import 'package:parking_reminder/config/privacy.dart';
import 'package:parking_reminder/notifications/overlay_notification.dart';
import 'package:parking_reminder/screens/auto_service_map_screen.dart';
import 'package:parking_reminder/screens/food_map_screen.dart';
import 'package:parking_reminder/screens/gas_station_map_screen.dart';
import 'package:parking_reminder/screens/pharmacy_map_screen.dart';
import 'package:parking_reminder/screens/police_map_screen.dart';
import 'package:parking_reminder/screens/shop_map_screen.dart';
import 'package:parking_reminder/screens/vulcanization_map_screen.dart';
import 'package:parking_reminder/services/ads_bootstrap.dart';
import 'package:parking_reminder/services/app_analytics.dart';
import 'package:parking_reminder/services/notification_service.dart';
import 'package:parking_reminder/services/parking_monitor.dart';
import 'package:parking_reminder/services/parking_service.dart';
import 'package:parking_reminder/services/parking_session_tracker.dart';
import 'package:parking_reminder/utils/location_disclosure_gate.dart';
import 'package:parking_reminder/widgets/monitor_health_card.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:developer' as developer;

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  static void handleNotificationAction(String action, String? payload) {
    if (action == 'park') {
      developer.log('გადავდივართ პარკირების რეჟიმზე');
      final intent = AndroidIntent(
        action: 'action_view',
        package: 'ge.msda.parking',
      );
      intent.launch();
    } else if (action == 'cancel') {
      developer.log('მომხმარებელმა გააუქმა შეტყობინება');
    }
  }

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with WidgetsBindingObserver {
  static const _minimizeChannel = MethodChannel('com.lukacode.sosapp/minimize');
  final ParkingService _parkingService = ParkingService();
  late final ParkingSessionTracker _session;
  String? _activeLotLabel;
  bool _isLoading = true;
  StreamSubscription<MonitorEvent>? _monitorSub;
  String? _promptLots;
  double? _promptLat;
  double? _promptLng;
  bool _startingParking = false;
  late final Future<String?> _backgroundUrl;
  MonitorHealth? _health;
  bool _oemOpened = false;
  BannerAd? _banner;
  bool _bannerReady = false;
  bool _showButtons = false;
  bool _showSOSButtons = false;

  final List<Map<String, dynamic>> _serviceButtons = [
    {'icon': 'security-agent.png', 'title': 'პოლიცია'},
    {'icon': 'food.png', 'title': 'კვება'},
    {'icon': 'cart.png', 'title': 'მაღაზია'},
    {'icon': 'garage.png', 'title': 'ავტოსერვისი'},
    {'icon': 'tires.png', 'title': 'ვულკანიზაცია'},
    {'icon': 'pharmacy.png', 'title': 'აფთიაქი'},
    {'icon': 'gasstation.png', 'title': 'საწვავი'},
  ];

  final List<Map<String, dynamic>> _sosButtons = [
    {'title': '112', 'icon': 'security-agent.png', 'phone': '112'},
    {'title': 'დაზღვევა', 'icon': 'security-agent.png', 'phone': '0322422222'},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session = ParkingSessionTracker(onLeftLot: _onLeftActiveLot);
    _backgroundUrl = fetchBackgroundImageUrl().catchError((Object _) => null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_initializeApp());
    });
  }

  Future<void> _initializeApp() async {
    setState(() => _isLoading = true);
    try {
      await NotificationService.initialize(onActionCallback: _onNotificationAction);
      await _syncSessionLabel();
      unawaited(_loadBanner());
      if (!await _ensureLocationPermission()) return;
      _monitorSub ??= ParkingMonitor.instance.events.listen(_onMonitorEvent);
      // Native monitoring runs from its own lot cache; the Firestore refresh
      // must not delay it.
      try {
        await ParkingMonitor.instance.start();
        await AppAnalytics.instance.monitorStarted(ok: true);
      } catch (e) {
        await AppAnalytics.instance.monitorStarted(ok: false);
        debugPrint('monitor start failed: $e');
      }
      unawaited(_parkingService.getAllParkings());
      await _consumePendingPrompt();
      await _reportNativePrompts();
      await _refreshHealth();
    } catch (e) {
      debugPrint('ERROR INITIALIZATION: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadBanner() async {
    if (!await AdsBootstrap.ensureReady() || !mounted) return;
    _banner = BannerAd(
      size: AdSize.banner,
      adUnitId: AdConfig.bannerId,
      listener: BannerAdListener(
        onAdLoaded: (Ad ad) {
          unawaited(AppAnalytics.instance.adBanner(outcome: 'loaded'));
          if (mounted) setState(() => _bannerReady = true);
        },
        onAdFailedToLoad: (Ad ad, LoadAdError error) {
          unawaited(
            AppAnalytics.instance.adBanner(
              outcome: 'failed',
              errorCode: '${error.code}',
            ),
          );
          ad.dispose();
        },
        onAdImpression: (Ad ad) {
          unawaited(AppAnalytics.instance.adBanner(outcome: 'impression'));
        },
        onAdClicked: (Ad ad) {
          unawaited(AppAnalytics.instance.adBanner(outcome: 'clicked'));
        },
      ),
      request: const AdRequest(),
    )..load();
  }

  Future<void> _syncSessionLabel() async {
    await _session.restore();
    if (mounted) setState(() => _activeLotLabel = _session.activeLot);
  }

  /// Native FGS is the only source of stay prompts and leave reminders.
  void _onMonitorEvent(MonitorEvent event) {
    if (event.type == 'left') {
      final String lot = event.lots.isNotEmpty
          ? event.lots.first
          : (_session.activeLot ?? '');
      unawaited(_session.onNativeLeft(lot));
      return;
    }
    if (event.type == 'prompt' &&
        event.lots.isNotEmpty &&
        !_session.hasActiveSession &&
        mounted) {
      unawaited(_reportNativePrompts());
      _showParkingNotification(
        event.lots.join(' ან '),
        latitude: event.latitude,
        longitude: event.longitude,
      );
    }
  }

  Future<void> _consumePendingPrompt() async {
    if (_session.hasActiveSession) return;
    final PendingPrompt? pending =
        await ParkingMonitor.instance.consumePendingPrompt();
    if (pending != null && mounted) {
      _showParkingNotification(
        pending.lots,
        latitude: pending.latitude,
        longitude: pending.longitude,
      );
    }
  }

  /// `parking_prompt_shown` counts native prompts, including those shown
  /// while the Flutter UI was not running.
  Future<void> _reportNativePrompts() async {
    try {
      final int count = await ParkingMonitor.instance.drainPromptCount();
      for (int i = 0; i < count; i++) {
        await AppAnalytics.instance.parkingPromptShown(lotOptionCount: 1);
      }
    } catch (_) {}
  }

  static const String _oemOpenedKey = 'oem_power_settings_opened';

  Future<void> _refreshHealth() async {
    try {
      final MonitorHealth h = await ParkingMonitor.instance.health();
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _health = h;
          _oemOpened = prefs.getBool(_oemOpenedKey) == true;
        });
      }
    } catch (_) {}
  }

  List<HealthIssue> get _healthIssues {
    final MonitorHealth? h = _health;
    if (h == null) return const <HealthIssue>[];
    return healthIssues(h, oemOpened: _oemOpened);
  }

  Future<void> _onHealthAction(HealthAction action) async {
    final ParkingMonitor m = ParkingMonitor.instance;
    try {
      switch (action) {
        case HealthAction.restartMonitor:
          await m.start();
          await Future<void>.delayed(const Duration(seconds: 1));
          await _refreshHealth();
        case HealthAction.locationServices:
          await Geolocator.openLocationSettings();
        case HealthAction.appPermissions:
          await m.openLocationSettings();
        case HealthAction.notifications:
          await m.openNotificationSettings();
        case HealthAction.fullScreenAlerts:
          await m.openFullScreenIntentSettings();
        case HealthAction.batteryOptimization:
          await m.openBatteryOptimizationSettings();
        case HealthAction.batterySaver:
          await m.openBatterySaverSettings();
        case HealthAction.oemPower:
          final SharedPreferences prefs = await SharedPreferences.getInstance();
          await prefs.setBool(_oemOpenedKey, true);
          await m.openOemPowerSettings();
      }
    } catch (e) {
      debugPrint('health action $action failed: $e');
    }
  }

  void _onLeftActiveLot(String lot) {
    if (!mounted) return;
    unawaited(AppAnalytics.instance.parkingSessionLeft());
    setState(() => _activeLotLabel = null);
    OverlayNotification.show(
      kind: 'left',
      context: context,
      title: 'დატოვეთ ლოტი № $lot',
      message:
          'გამორთეთ პარკირება ოფიციალურ აპში (MSDA / ge.msda.parking).',
      icon: const Icon(Icons.exit_to_app, color: Colors.white, size: 28),
      confirmLabel: 'გახსენით პარკირების აპი',
      cancelLabel: 'დახურვა',
      onConfirm: () => unawaited(_openParkingAppOrStore()),
      onCancel: () {},
      persistent: true,
    );
  }

  Future<bool> _ensureLocationPermission() async {
    // Full-screen Prominent Disclosure (WHAT/WHY/HOW + ვეთანხმები / უარყოფა)
    // MUST run before any system location permission dialog.
    if (!await _ensureLocationDisclosure()) return false;
    final LocationPermission existing = await Geolocator.checkPermission();
    if (existing == LocationPermission.deniedForever) {
      await AppAnalytics.instance.permissionResult(
        permission: 'location',
        status: 'denied_forever',
      );
      await ParkingMonitor.instance.openLocationSettings();
      return false;
    }
    if (existing == LocationPermission.denied) {
      final LocationPermission asked = await Geolocator.requestPermission();
      await AppAnalytics.instance.permissionResult(
        permission: 'location',
        status: asked.name,
      );
      if (asked == LocationPermission.denied ||
          asked == LocationPermission.deniedForever) {
        return false;
      }
    } else {
      await AppAnalytics.instance.permissionResult(
        permission: 'location',
        status: existing.name,
      );
    }
    if (Platform.isAndroid) {
      if (!await Geolocator.isLocationServiceEnabled()) {
        await Geolocator.openLocationSettings();
      }
      // Always/background — system dialog only; disclosure already covered usage.
      final bool always = await ParkingMonitor.instance.hasAlwaysLocation();
      if (!always) {
        final PermissionStatus alwaysStatus =
            await Permission.locationAlways.request();
        await AppAnalytics.instance.permissionResult(
          permission: 'location_always',
          status: alwaysStatus.name,
        );
      } else {
        await AppAnalytics.instance.permissionResult(
          permission: 'location_always',
          status: 'granted',
        );
      }
      // Notifications are separate from location disclosure (Play requirement).
      final PermissionStatus notifStatus =
          await Permission.notification.request();
      await AppAnalytics.instance.permissionResult(
        permission: 'notification',
        status: notifStatus.name,
      );
      final PermissionStatus activityStatus =
          await Permission.activityRecognition.request();
      await AppAnalytics.instance.permissionResult(
        permission: 'activity_recognition',
        status: activityStatus.name,
      );
      // Screen-off stay alerts need NotificationManager + FSI + (often) battery exemption.
      await ParkingMonitor.instance.ensureAlertChannels();
      await _ensureLockScreenAlertDelivery();
    }
    return true;
  }

  /// Android 13+ POST_NOTIFICATIONS, API 34+ full-screen intent, battery opt-out.
  Future<void> _ensureLockScreenAlertDelivery() async {
    if (!Platform.isAndroid || !mounted) return;
    try {
      final MonitorHealth status = await ParkingMonitor.instance.health();
      debugPrint('monitor health ${status.raw}');
      // Each system settings screen is opened automatically once; afterwards
      // the home-screen status card offers it.
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      if (!status.canUseFullScreenIntent &&
          prefs.getBool('asked_fsi_v22') != true) {
        await prefs.setBool('asked_fsi_v22', true);
        await ParkingMonitor.instance.openFullScreenIntentSettings();
      } else if (!status.ignoringBatteryOptimizations &&
          prefs.getBool('asked_battery_opt_v21') != true) {
        await prefs.setBool('asked_battery_opt_v21', true);
        await ParkingMonitor.instance.openBatteryOptimizationSettings();
      }
    } catch (e) {
      debugPrint('lock-alert delivery check failed: $e');
    }
  }

  Future<bool> _ensureLocationDisclosure() async {
    if (!mounted) return false;
    return ensureLocationDisclosureAccepted(context);
  }

  Future<void> _openPrivacyPolicy() async {
    await launchUrl(
      Uri.parse(PrivacyConfig.policyUrl),
      mode: LaunchMode.externalApplication,
    );
  }

  void _showParkingNotification(
    String lotsText, {
    double? latitude,
    double? longitude,
  }) {
    if (_session.hasActiveSession || !mounted) return;
    // A newer prompt replaces an older one; the leave dialog stays on top.
    if (OverlayNotification.kind == 'left') return;
    _promptLots = lotsText;
    _promptLat = latitude;
    _promptLng = longitude;
    OverlayNotification.show(
        kind: 'prompt',
        context: context,
        title: 'ლოტი № $lotsText',
        message:
            'ფასიან პარკირების ადგილზე ხართ. გსურთ დარჩეთ და ოფიციალურ აპში ჩართოთ პარკირება?',
        duration: const Duration(seconds: 10),
        icon: const Icon(Icons.directions_car, color: Colors.white, size: 28),
        confirmLabel: 'გახსენით პარკირების აპი',
        cancelLabel: 'არ ვჩერდები',
        onConfirm: () => _startParking(lotsText),
        onCancel: () => _cancelParking(),
        onExit: () => _cancelParking(),
        persistent: true,
      );
  }

  void _onNotificationAction(String action, String? payload) async {
    if (action == 'open_app') {
      // თუ აპლიკაცია ბექგრაუნდში იყო, ვხსნით მას
      if (ModalRoute.of(context)?.isCurrent != true) {
        final intent = AndroidIntent(
          action: 'android.intent.action.MAIN',
          category: 'android.intent.category.LAUNCHER',
          package: 'com.lukacode.sosapp',
          flags: [Flag.FLAG_ACTIVITY_NEW_TASK],
        );
        await intent.launch();
      }
      
      if (payload != null && payload.isNotEmpty) {
        _showParkingNotification(payload);
      }
    } else if (action == 'open_official_app' || action == 'exit') {
      await _openParkingAppOrStore();
    } else if (action == 'cancel') {
      // ვაუქმებთ შეტყობინებას
      await NotificationService.cancelNotification(1);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_onResumed());
    }
  }

  Future<void> _onResumed() async {
    final DateTime? shownAt = OverlayNotification.shownAt;
    if (OverlayNotification.kind == 'prompt' &&
        shownAt != null &&
        DateTime.now().difference(shownAt) > const Duration(minutes: 10)) {
      OverlayNotification.dismiss();
    }
    await _syncSessionLabel();
    // Never start monitoring (or any permission flow) before the prominent
    // disclosure is accepted and location is granted.
    if (await isLocationDisclosureAccepted()) {
      final LocationPermission p = await Geolocator.checkPermission();
      if (p == LocationPermission.always || p == LocationPermission.whileInUse) {
        try {
          await ParkingMonitor.instance.start();
        } catch (_) {}
        await _consumePendingPrompt();
      }
    }
    await _reportNativePrompts();
    await _refreshHealth();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_monitorSub?.cancel());
    _banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          // ფონი: დინამიური ან asset, ორივეს აქვს fallback და errorBuilder
          FutureBuilder<String?>(
            future: _backgroundUrl,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final imageUrl = snapshot.data;
              if (imageUrl != null && imageUrl.isNotEmpty) {
                return Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (context, error, stackTrace) {
                    return Image.asset(
                      'assets/background_image.jpg',
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      errorBuilder: (context, error, stackTrace) {
                        return Container(color: Colors.black);
                      },
                    );
                  },
                );
              }
              return Image.asset(
                'assets/background_image.jpg',
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                errorBuilder: (context, error, stackTrace) {
                  return Container(color: Colors.black);
                },
              );
            },
          ),
          // გამჭვირვალე შავი ფენა ტექსტისთვის
          Container(
            color: Colors.black.withValues(alpha: 0.3),
            width: double.infinity,
            height: double.infinity,
          ),
          // ტექსტი Column-ში
          Positioned(
            top: 80,
            left: 0,
            right: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'ზონალური პარკირების',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    height: 1.2,
                  ),
                  textAlign: TextAlign.center,
                ),
                const Text(
                  'კონტროლის სისტემა',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    height: 1.2,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                const Text(
                  'აპლიკაცია შეგიძლიათ ჩაკეცოთ;\n ავტომატურად ჩაირთვება\n ზონალურ პარკირაზე.',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                    fontWeight: FontWeight.normal,
                    height: 1.3,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    Text(
                      '!',
                      style: TextStyle(
                        color: Colors.red,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'ყოველთვის გადაამოწმეთ\nლოტის ნომერი',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    SizedBox(width: 8),
                    Text(
                      '!',
                      style: TextStyle(
                        color: Colors.red,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                if (_healthIssues.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  MonitorHealthCard(
                    issues: _healthIssues,
                    onAction: (HealthAction a) => unawaited(_onHealthAction(a)),
                  ),
                ],
                if (_activeLotLabel != null) ...[
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'აქტიური ლოტი № $_activeLotLabel',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'პარკირება წუთებში ითვლება. ლოტიდან გასვლისას გამორთეთ ოფიციალურ აპში.',
                            style: TextStyle(color: Colors.white70, fontSize: 13),
                            textAlign: TextAlign.center,
                          ),
                          TextButton(
                            onPressed: () => unawaited(_openParkingAppOrStore()),
                            child: const Text('გახსენით პარკირების აპი'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 30),
                // SOS ღილაკი
                if (!_showButtons && !_showSOSButtons)
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.3),
                          spreadRadius: 2,
                          blurRadius: 5,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _showSOSButtons = true;
                          });
                          unawaited(AppAnalytics.instance.sosOpened());
                        },
                        borderRadius: BorderRadius.circular(30),
                        child: const Center(
                          child: Text(
                            'SOS',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // ჩაკეცვის და გამორთვის ღილაკები
          Positioned(
            top: 40,
            right: 20,
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.5),
                    shape: BoxShape.circle,
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => unawaited(_openPrivacyPolicy()),
                      borderRadius: BorderRadius.circular(20),
                      child: const Center(
                        child: Icon(
                          Icons.privacy_tip_outlined,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.5),
                    shape: BoxShape.circle,
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: _minimizeApp,
                      borderRadius: BorderRadius.circular(20),
                      child: const Tooltip(
                        message: 'ჩაკეცვა',
                        child: Center(
                          child: Icon(
                            Icons.minimize,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.5),
                    shape: BoxShape.circle,
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: _terminateApp,
                      borderRadius: BorderRadius.circular(20),
                      child: const Tooltip(
                        message: 'გათიშვა',
                        child: Center(
                          child: Icon(
                            Icons.close,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_bannerReady && _banner != null && !(_health?.keyguardLocked ?? false))
            Positioned(
              left: 0,
              right: 0,
              bottom: 78,
              child: SizedBox(
                height: 50,
                child: AdWidget(ad: _banner!),
              ),
            ),
          // სერვისების ღილაკი
          Positioned(
            left: 20,
            right: 20,
            bottom: 20,
            child: Container(
              height: 50,
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(25),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    spreadRadius: 2,
                    blurRadius: 5,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _showButtons = true;
                      _showSOSButtons = false;
                    });
                    unawaited(AppAnalytics.instance.servicesOpened());
                  },
                  borderRadius: BorderRadius.circular(25),
                  child: const Center(
                    child: Text(
                      'სერვისები',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // SOS ღილაკები
          if (_showSOSButtons)
            Positioned.fill(
              child: Container(
                color: Colors.black.withValues(alpha: 0.7),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      'სასწრაფოდ დაკავშირება',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 40),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: _sosButtons.map((button) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Container(
                            width: 120,
                            height: 120,
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(15),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.3),
                                  spreadRadius: 2,
                                  blurRadius: 5,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () async {
                                  final String phone =
                                      button['phone']?.toString() ?? '';
                                  unawaited(
                                    AppAnalytics.instance.sosCall(
                                      target: phone == '112'
                                          ? 'emergency'
                                          : 'insurance',
                                    ),
                                  );
                                  final Uri url = Uri(
                                    scheme: 'tel',
                                    path: phone,
                                  );
                                  if (await canLaunchUrl(url)) {
                                    await launchUrl(url);
                                  } else {
                                    throw 'Could not launch $url';
                                  }
                                },
                                borderRadius: BorderRadius.circular(15),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Image.asset(
                                      'assets/${button['icon']}',
                                      width: 40,
                                      height: 40,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      button['title'],
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 40),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _showSOSButtons = false;
                        });
                      },
                      child: const Text(
                        'დახურვა',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          // სერვისების ღილაკები
          if (_isLoading)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x66000000),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
          if (_showButtons)
            Positioned.fill(
              child: Container(
                color: Colors.black.withValues(alpha: 0.7),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      'აირჩიეთ სერვისი',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 40),
                    Expanded(
                      child: GridView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          childAspectRatio: 1,
                          crossAxisSpacing: 20,
                          mainAxisSpacing: 20,
                        ),
                        itemCount: _serviceButtons.length,
                        itemBuilder: (context, index) {
                          final service = _serviceButtons[index];
                          return Container(
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(15),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.3),
                                  spreadRadius: 2,
                                  blurRadius: 5,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () {
                                  final String title =
                                      service['title']?.toString() ?? '';
                                  unawaited(
                                    AppAnalytics.instance.serviceTapped(
                                      serviceKey: _serviceAnalyticsKey(title),
                                    ),
                                  );
                                  if (title == 'აფთიაქი') {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const PharmacyMapScreen(),
                                      ),
                                    );
                                  } else if (title == 'პოლიცია') {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const PoliceMapScreen(),
                                      ),
                                    );
                                  } else if (title == 'კვება') {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const FoodMapScreen(),
                                      ),
                                    );
                                  } else if (title == 'მაღაზია') {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const ShopMapScreen(),
                                      ),
                                    );
                                  } else if (title == 'ავტოსერვისი') {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const AutoServiceMapScreen(),
                                      ),
                                    );
                                  } else if (title == 'ვულკანიზაცია') {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const VulcanizationMapScreen(),
                                      ),
                                    );
                                  } else if (title == 'საწვავი') {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const GasStationMapScreen(),
                                      ),
                                    );
                                  }
                                },
                                borderRadius: BorderRadius.circular(15),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Image.asset(
                                      'assets/${service['icon']}',
                                      width: 40,
                                      height: 40,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      service['title'],
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _showButtons = false;
                        });
                      },
                      child: const Text(
                        'დახურვა',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openParkingAppOrStore() async {
    const packageName = 'ge.msda.parking';
    try {
      final didLaunch = await LaunchApp.openApp(
        androidPackageName: packageName,
        openStore: false,
      );
      if (didLaunch != 1) {
        // თუ აპი არ არის, გავხსნათ Play Store
        final url = 'https://play.google.com/store/apps/details?id=ge.msda.parking';
        if (await canLaunchUrl(Uri.parse(url))) {
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
          await AppAnalytics.instance.parkingMsdaOpen(outcome: 'store');
        } else {
          await AppAnalytics.instance.parkingMsdaOpen(outcome: 'failed');
        }
      } else {
        await AppAnalytics.instance.parkingMsdaOpen(outcome: 'app');
      }
    } catch (e) {
      // fallback: გახსენი Play Store
      final url = 'https://play.google.com/store/apps/details?id=ge.msda.parking';
      if (await canLaunchUrl(Uri.parse(url))) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        await AppAnalytics.instance.parkingMsdaOpen(outcome: 'store');
      } else {
        await AppAnalytics.instance.parkingMsdaOpen(outcome: 'failed');
      }
    }
  }

  Future<void> _startParking(String lotNumber) async {
    if (_startingParking) return;
    _startingParking = true;
    try {
      final bool multiLot = lotNumber.contains(' ან ');
      await AppAnalytics.instance.parkingPromptAccepted(multiLot: multiLot);
      // Open MSDA first: the session position must not delay or block it.
      await _openParkingAppOrStore();
      final (double, double)? pos = await _sessionPosition();
      if (pos == null) {
        debugPrint('start parking: no position, session not started');
        return;
      }
      final String mainLot = lotNumber.split(' ან ').first;
      await _parkingService.saveUserParking(
        lotNumber: mainLot,
        latitude: pos.$1,
        longitude: pos.$2,
        startTime: DateTime.now(),
      );
      await _session.beginSession(
        lotNumber: mainLot,
        latitude: pos.$1,
        longitude: pos.$2,
      );
      await AppAnalytics.instance.parkingSessionStarted();
      if (mounted) setState(() => _activeLotLabel = mainLot);
    } catch (e) {
      debugPrint('Error starting parking: $e');
    } finally {
      _startingParking = false;
    }
  }

  /// The prompt's stop point (where the car is), else a bounded fresh fix,
  /// else a recent last-known position.
  Future<(double, double)?> _sessionPosition() async {
    final double? lat = _promptLat;
    final double? lng = _promptLng;
    if (lat != null && lng != null) return (lat, lng);
    try {
      final Position p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return (p.latitude, p.longitude);
    } catch (_) {}
    try {
      final Position? p = await Geolocator.getLastKnownPosition();
      // Old devices may hold a last-known fix from another place entirely.
      if (p != null &&
          DateTime.now().difference(p.timestamp) < const Duration(minutes: 2)) {
        return (p.latitude, p.longitude);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _terminateApp() async {
    try {
      await AppAnalytics.instance.appTerminated();
      await _parkingService.endParking();
      await ParkingMonitor.instance.clearSession();
      await NotificationService.cancelAll();
      await ParkingMonitor.instance.shutdownAndExit();
    } catch (e) {
      debugPrint('Error terminating app: $e');
      exit(0);
    }
  }

  Future<void> _minimizeApp() async {
    try {
      await AppAnalytics.instance.appMinimized();
      if (Platform.isAndroid) {
        // გამოვიყენოთ Android-ის ნატიური მეთოდი აპლიკაციის მინიმიზაციისთვის
        await _minimizeChannel.invokeMethod('moveTaskToBack');
        await ParkingMonitor.instance.start();
      }
    } catch (e) {
      debugPrint('Error minimizing app: $e');
      await ParkingMonitor.instance.start();
    }
  }

  String _serviceAnalyticsKey(String title) {
    switch (title) {
      case 'პოლიცია':
        return 'police';
      case 'კვება':
        return 'food';
      case 'მაღაზია':
        return 'shop';
      case 'ავტოსერვისი':
        return 'auto_service';
      case 'ვულკანიზაცია':
        return 'vulcanization';
      case 'აფთიაქი':
        return 'pharmacy';
      case 'საწვავი':
        return 'fuel';
      default:
        return 'other';
    }
  }

  // Remote Config-დან სურათის URL-ის წამოღების ფუნქცია
  Future<String?> fetchBackgroundImageUrl() async {
    final remoteConfig = FirebaseRemoteConfig.instance;
    await remoteConfig.setConfigSettings(RemoteConfigSettings(
      fetchTimeout: const Duration(seconds: 10),
      minimumFetchInterval: const Duration(minutes: 5),
    ));
    await remoteConfig.fetchAndActivate();
    return remoteConfig.getString('background_image_url');
  }

  Future<void> _cancelParking() async {
    await AppAnalytics.instance.parkingPromptDeclined();
    await NotificationService.cancelAll();
    OverlayNotification.dismiss();
    final (double, double)? pos = await _sessionPosition();
    await ParkingMonitor.instance.declinePrompt(
      lots: _promptLots ?? '',
      latitude: pos?.$1 ?? 0,
      longitude: pos?.$2 ?? 0,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('არ ვჩერდებით — 10 წუთი აღარ შეგეკითხებით'),
          duration: Duration(seconds: 3),
        ),
      );
    }
  }
}
