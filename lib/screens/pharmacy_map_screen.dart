import 'package:flutter/material.dart';
import 'places_map_screen.dart';

class PharmacyMapScreen extends StatelessWidget {
  const PharmacyMapScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PlacesMapScreen(
      title: 'ახლომდებარე აფთიაქები',
      placeType: 'pharmacy',
      keyword: 'აფთიაქი',
      icon: Icons.local_pharmacy,
      appBarColor: Colors.red,
    );
  }
}
