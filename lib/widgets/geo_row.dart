import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where the driver was when the entry was submitted. Shows "not recorded" when GPS was off/denied.
class GeoRow extends StatelessWidget {
  final double? lat;
  final double? lng;
  final double accuracy;
  final bool mocked;
  const GeoRow({super.key, this.lat, this.lng, this.accuracy = 0, this.mocked = false});

  @override
  Widget build(BuildContext context) {
    if (lat == null || lng == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 4),
        child: Text('Location: not recorded', style: TextStyle(color: Colors.grey)),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.place_outlined, size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${lat!.toStringAsFixed(5)}, ${lng!.toStringAsFixed(5)}'
              '${accuracy > 0 ? '  (±${accuracy.round()} m)' : ''}',
            ),
          ),
          TextButton(
            onPressed: () => launchUrl(
              Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
              mode: LaunchMode.externalApplication,
            ),
            child: const Text('Open map'),
          ),
        ]),
        if (mocked)
          const Text('Warning: phone reported a mock (fake) location',
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}
