import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Starts the Mobile Ads SDK only after the first frame and after WebView was
/// initialized on the UI thread (see `warmUpWebView` in MainActivity). Banner
/// loads must await [ensureReady]; on old WebView builds an earlier load
/// deadlocks the UI thread.
class AdsBootstrap {
  AdsBootstrap._();

  static const MethodChannel _channel =
      MethodChannel('com.lukacode.sosapp/monitor');
  static Future<bool>? _ready;

  /// False when ads must not be used on this device (no usable WebView).
  static Future<bool> ensureReady() => _ready ??= _init();

  static Future<bool> _init() async {
    try {
      if (Platform.isAndroid &&
          await _channel.invokeMethod<bool>('warmUpWebView') != true) {
        return false;
      }
      await MobileAds.instance.initialize();
      return true;
    } catch (_) {
      return false;
    }
  }
}
