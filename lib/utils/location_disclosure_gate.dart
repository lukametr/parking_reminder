import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/privacy.dart';
import '../screens/location_disclosure_screen.dart';
import '../services/app_analytics.dart';

/// Whether the disclosure was accepted earlier; never shows UI.
Future<bool> isLocationDisclosureAccepted() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  return prefs.getBool(PrivacyConfig.disclosureAcceptedKey) == true;
}

/// Ensures Play Prominent Disclosure was accepted before any location API.
Future<bool> ensureLocationDisclosureAccepted(BuildContext context) async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(PrivacyConfig.disclosureAcceptedKey) == true) {
    return true;
  }
  if (!context.mounted) return false;
  await AppAnalytics.instance.disclosureShown();
  if (!context.mounted) return false;
  final bool accepted = await LocationDisclosureScreen.present(context);
  await AppAnalytics.instance.disclosureResult(accepted: accepted);
  if (accepted) {
    await prefs.setBool(PrivacyConfig.disclosureAcceptedKey, true);
  }
  return accepted;
}
