import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/native/native_bridge.dart';
import '../../core/utils/platform_utils.dart';
import '../legal/legal_links.dart';
import 'gps_constants.dart';
import 'gps_models.dart';
import 'gps_prefs.dart';

/// Settings of the GPS Camera (quality, saving, helpers, widget). The stamp design itself is edited on the camera screen,
/// where the live preview is.
class GpsSettingsScreen extends ConsumerWidget {
  const GpsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(gpsPrefsProvider);
    final n = ref.read(gpsPrefsProvider.notifier);
    final cs = Theme.of(context).colorScheme;

    Widget head(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: Text(t.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: cs.primary)),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('GPS Camera settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          head('Photo quality'),
          for (final q in CaptureQuality.values)
            RadioListTile<CaptureQuality>(
              value: q,
              groupValue: p.quality,
              onChanged: (v) => n.update(p.copyWith(quality: v)),
              title: Text(q.label),
              subtitle: Text(q.hint),
            ),
          head('Picture shape'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<AspectChoice>(
              segments: [for (final a in AspectChoice.values) ButtonSegment(value: a, label: Text(a.label))],
              selected: {p.aspect},
              onSelectionChanged: (s) => n.update(p.copyWith(aspect: s.first)),
            ),
          ),
          head('Saving'),
          SwitchListTile(
            value: p.saveOriginal,
            onChanged: (v) => n.update(p.copyWith(saveOriginal: v)),
            title: const Text('Also save the photo without the stamp'),
            subtitle: const Text('The clean original, exactly as the camera made it (not cropped).'),
          ),
          SwitchListTile(
            value: p.exifGps,
            onChanged: (v) => n.update(p.copyWith(exifGps: v)),
            title: const Text('Write the location into the photo file'),
            subtitle: const Text('Hidden GPS data (EXIF) so gallery apps can show the place. This is independent from what the stamp shows. Sharing from Fyleon never sends this hidden data.'),
          ),
          ListTile(
            leading: const Icon(Icons.folder_rounded),
            title: const Text('Where are my photos?'),
            subtitle: const Text('Gallery album  "${GpsConfig.albumName}"  (Pictures folder).'),
          ),
          head('Camera helpers'),
          SwitchListTile(value: p.grid, onChanged: (v) => n.update(p.copyWith(grid: v)), title: const Text('Grid lines')),
          SwitchListTile(value: p.level, onChanged: (v) => n.update(p.copyWith(level: v)), title: const Text('Level (horizon line)')),
          SwitchListTile(value: p.haptic, onChanged: (v) => n.update(p.copyWith(haptic: v)), title: const Text('Vibration feedback')),
          SwitchListTile(
            value: p.clickSound,
            onChanged: (v) => n.update(p.copyWith(clickSound: v)),
            title: const Text('Extra click sound'),
            subtitle: const Text('The phone\'s own shutter sound follows the phone\'s sound settings and cannot be changed by an app.'),
          ),
          ListTile(
            title: const Text('Self-timer'),
            trailing: DropdownButton<int>(
              value: p.timerSeconds,
              onChanged: (v) => n.update(p.copyWith(timerSeconds: v ?? 0)),
              items: const [
                DropdownMenuItem(value: 0, child: Text('Off')),
                DropdownMenuItem(value: 3, child: Text('3 s')),
                DropdownMenuItem(value: 5, child: Text('5 s')),
                DropdownMenuItem(value: 10, child: Text('10 s')),
              ],
            ),
          ),
          if (isAndroid) ...[
            head('Home screen'),
            ListTile(
              leading: const Icon(Icons.widgets_rounded),
              title: const Text('Add the GPS Camera widget'),
              subtitle: const Text('One tap on your home screen opens the camera. Nothing runs in the background.'),
              onTap: () async {
                final ok = await NativeBridge.instance.pinGpsWidget();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(ok ? 'Confirm the widget on your home screen.' : 'Your launcher cannot add it from here. Long-press the home screen, choose Widgets, and pick "Fyleon GPS Camera".'),
                ));
              },
            ),
          ],
          head('About this camera'),
          const ListTile(
            leading: Icon(Icons.privacy_tip_rounded),
            title: Text('Your photos and your location stay on this phone'),
            subtitle: Text('Fyleon uploads nothing. The address comes from your phone\'s own geocoder; the map picture and the optional weather are small web requests that contain the coordinates of the photo spot only.'),
          ),
          const ListTile(
            leading: Icon(Icons.explore_rounded),
            title: Text('Compass'),
            subtitle: Text('Shows magnetic north (not true north). Metal and magnets nearby disturb it.'),
          ),
          const ListTile(
            leading: Icon(Icons.hdr_off_rounded),
            title: Text('HDR / night mode'),
            subtitle: Text('Not offered in this version: the phone\'s camera engine does not let Fyleon switch them on in a reliable way.'),
          ),
          const ListTile(
            leading: Icon(Icons.map_rounded),
            title: Text('Map'),
            subtitle: Text(GpsConfig.tileAttribution),
          ),
          ListTile(
            leading: const Icon(Icons.shield_rounded),
            title: const Text('Privacy policy'),
            trailing: const Icon(Icons.open_in_new_rounded, size: 18),
            onTap: () => NativeBridge.instance.openUrl(LegalLinks.privacy),
          ),
          ListTile(
            leading: const Icon(Icons.fact_check_rounded),
            title: const Text('Data safety'),
            trailing: const Icon(Icons.open_in_new_rounded, size: 18),
            onTap: () => NativeBridge.instance.openUrl(LegalLinks.dataSafety),
          ),
          ListTile(
            leading: const Icon(Icons.restart_alt_rounded),
            title: const Text('Reset the stamp design'),
            subtitle: const Text('Back to the first design at the bottom. Your own texts stay.'),
            onTap: () {
              ref.read(stampSettingsProvider.notifier).reset();
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Stamp design reset.')));
            },
          ),
        ],
      ),
    );
  }
}
