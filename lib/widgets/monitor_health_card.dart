import 'package:flutter/material.dart';

import '../services/parking_monitor.dart';

enum HealthAction {
  restartMonitor,
  locationServices,
  appPermissions,
  notifications,
  fullScreenAlerts,
  batteryOptimization,
  batterySaver,
  oemPower,
}

class HealthIssue {
  const HealthIssue(this.action, this.text, this.button);

  final HealthAction action;
  final String text;
  final String button;
}

/// Things that stop background detection or alerts, most severe first.
/// Empty when everything needed is in place.
List<HealthIssue> healthIssues(MonitorHealth h, {required bool oemOpened}) {
  if (h.isEmpty) return const <HealthIssue>[];
  final List<HealthIssue> out = <HealthIssue>[];
  if (!h.locationEnabled) {
    out.add(const HealthIssue(
      HealthAction.locationServices,
      'ტელეფონის მდებარეობა (GPS) გამორთულია.',
      'ჩართვა',
    ));
  }
  if (!h.fineLocation || !h.backgroundLocation) {
    out.add(const HealthIssue(
      HealthAction.appPermissions,
      'მდებარეობის ნებართვა: აირჩიეთ „ყოველთვის დაშვება“ და „ზუსტი მდებარეობა“.',
      'ნებართვები',
    ));
  }
  if (h.monitorWanted && !h.fgsRunning) {
    out.add(const HealthIssue(
      HealthAction.restartMonitor,
      'ფონური მონიტორინგი გაჩერებულია.',
      'ხელახლა ჩართვა',
    ));
  }
  if (!h.notificationsAllowed) {
    out.add(const HealthIssue(
      HealthAction.notifications,
      'შეტყობინებები გამორთულია — ლოტის შეთავაზებას და გასვლის შეხსენებას ვერ ნახავთ.',
      'შეტყობინებები',
    ));
  }
  if (h.batterySaverLimitsLocation) {
    out.add(const HealthIssue(
      HealthAction.batterySaver,
      'ბატარეის დაზოგვის რეჟიმი ზღუდავს GPS-ს ჩაკეტილ ეკრანზე. '
          'გამორთეთ, ან პარამეტრებში მდებარეობა არ შეზღუდოთ.',
      'ბატარეის დაზოგვა',
    ));
  }
  if (!h.ignoringBatteryOptimizations) {
    out.add(const HealthIssue(
      HealthAction.batteryOptimization,
      'ბატარეის ოპტიმიზაციამ შეიძლება აპი ფონზე გააჩეროს. აირჩიეთ „შეუზღუდავი“.',
      'ბატარეა',
    ));
  }
  if (h.isAggressiveOem && !oemOpened) {
    out.add(const HealthIssue(
      HealthAction.oemPower,
      'ამ ტელეფონზე ჩართეთ „ავტოგაშვება“ / „ფონზე მუშაობა“ აპისთვის.',
      'ფონური მუშაობა',
    ));
  }
  if (!h.canUseFullScreenIntent) {
    out.add(const HealthIssue(
      HealthAction.fullScreenAlerts,
      'ჩაკეტილ ეკრანზე სრულეკრანიანი გაფრთხილება გამორთულია.',
      'ჩართვა',
    ));
  }
  if (!h.activityRecognition) {
    out.add(const HealthIssue(
      HealthAction.appPermissions,
      '„ფიზიკური აქტივობის“ ნებართვა აუმჯობესებს მანქანიდან გადმოსვლის ამოცნობას.',
      'ნებართვები',
    ));
  }
  return out;
}

class MonitorHealthCard extends StatelessWidget {
  const MonitorHealthCard({
    super.key,
    required this.issues,
    required this.onAction,
  });

  final List<HealthIssue> issues;
  final ValueChanged<HealthAction> onAction;

  @override
  Widget build(BuildContext context) {
    if (issues.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.7)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.orangeAccent, size: 20),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'ავტომატური ამოცნობა შეიძლება არ იმუშაოს',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            // At most three, so the home column never overflows small screens.
            for (final HealthIssue issue in issues.take(3))
              Row(
                children: [
                  Expanded(
                    child: Text(
                      issue.text,
                      style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ),
                  TextButton(
                    onPressed: () => onAction(issue.action),
                    child: Text(issue.button),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
