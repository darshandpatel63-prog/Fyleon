import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/native/native_bridge.dart';
import '../files/application/browse_controller.dart';
import '../legal/legal_actions.dart';
import '../legal/legal_links.dart';
import '../viewer/viewer_prefs.dart';

enum _Kind { runtime, special }

class _Perm {
  const _Perm(this.id, this.icon, this.title, this.why, this.kind, {this.android = const [], this.handler});

  final String id;
  final IconData icon;
  final String title;
  final String why;
  final _Kind kind;

  /// Android permission names (used to switch it off on Android 13+).
  final List<String> android;
  final Permission? handler;
}

const _perms = <_Perm>[
  _Perm('camera', Icons.photo_camera_rounded, 'Camera', 'GPS Camera photos and scanning the QR code of Fyleon Dash.', _Kind.runtime,
      android: ['android.permission.CAMERA'], handler: Permission.camera),
  _Perm('location', Icons.location_on_rounded, 'Location', 'GPS Camera: the place, address and coordinates on the photo. Used only while the camera is open.', _Kind.runtime,
      android: ['android.permission.ACCESS_FINE_LOCATION', 'android.permission.ACCESS_COARSE_LOCATION'], handler: Permission.locationWhenInUse),
  _Perm('microphone', Icons.mic_rounded, 'Microphone', 'Voice Recorder: records only after you tap Start, and only while Fyleon is open. Nothing is uploaded.', _Kind.runtime,
      android: ['android.permission.RECORD_AUDIO'], handler: Permission.microphone),
  _Perm('notifications', Icons.notifications_rounded, 'Notifications', 'Playback controls in the notification and on the lock screen.', _Kind.runtime,
      android: ['android.permission.POST_NOTIFICATIONS'], handler: Permission.notification),
  _Perm('allfiles', Icons.folder_shared_rounded, 'All files access', 'Browse every folder, open and manage files. Optional: Fyleon still opens files you pick without it.', _Kind.special),
  _Perm('install', Icons.android_rounded, 'Install apps', 'Hands an APK file that YOU choose to Android\'s installer.', _Kind.special, handler: Permission.requestInstallPackages),
  _Perm('usage', Icons.data_usage_rounded, 'Usage access', 'Shows app sizes, cache sizes and when apps were last used (Apps screen).', _Kind.special),
];

/// Settings > Permissions: every permission Fyleon can use, why, and a switch for each.
/// Honest about Android: an app cannot give itself a permission silently. Switching ON shows the Android question
/// (or opens the Android page); switching OFF is done by Android (on Android 13+ when Fyleon is closed) or in the Android page.
class PermissionsScreen extends ConsumerStatefulWidget {
  const PermissionsScreen({super.key});

  @override
  ConsumerState<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends ConsumerState<PermissionsScreen> with WidgetsBindingObserver {
  final Map<String, bool> _on = {};
  final Map<String, bool> _blocked = {};
  final Set<String> _offOnClose = {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // back from the Android settings page: read the new state
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final on = <String, bool>{};
    final blocked = <String, bool>{};
    for (final p in _perms) {
      try {
        if (p.id == 'allfiles') {
          on[p.id] = await hasAllFilesAccess();
        } else if (p.id == 'usage') {
          on[p.id] = await NativeBridge.instance.hasUsageAccess();
        } else if (p.handler != null) {
          final s = await p.handler!.status;
          on[p.id] = s.isGranted || s.isLimited;
          blocked[p.id] = s.isPermanentlyDenied;
        }
      } catch (_) {
        on[p.id] = false;
      }
    }
    if (!mounted) return;
    setState(() {
      _on
        ..clear()
        ..addAll(on);
      _blocked
        ..clear()
        ..addAll(blocked);
      // a permission that Android really switched off needs no pending note any more
      _offOnClose.removeWhere((id) => _on[id] != true);
      _loaded = true;
    });
  }

  void _say(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 4)));
  }

  Future<void> _turnOn(_Perm p) async {
    try {
      if (p.id == 'allfiles') {
        final ok = await requestAllFilesAccess();
        if (!ok) _say('Allow "All files access" for Fyleon in the Android page, then come back.');
      } else if (p.id == 'usage') {
        await NativeBridge.instance.openUsageAccess();
        _say('Switch on "Fyleon" in the Android page, then come back.');
      } else if (p.handler != null) {
        if (_blocked[p.id] == true) {
          _say('Android will not ask again. Switch it on in the Android page.');
          await openAppSettings();
        } else {
          final s = await p.handler!.request();
          if (s.isPermanentlyDenied) {
            _say('Android will not ask again. Switch it on in the Android page.');
            await openAppSettings();
          }
        }
      }
    } catch (_) {
      await openAppSettings();
    }
    await _refresh();
  }

  Future<void> _turnOff(_Perm p) async {
    if (p.kind == _Kind.runtime && p.android.isNotEmpty) {
      var any = false;
      for (final name in p.android) {
        if (await NativeBridge.instance.revokePermission(name)) any = true;
      }
      if (any) {
        setState(() => _offOnClose.add(p.id));
        _say('${p.title} will be switched off by Android when you close Fyleon.');
        return;
      }
    }
    // Android 12 and older, or a special access: Android's own page does it
    _say('Switch ${p.title} off in the Android page.');
    if (p.id == 'usage') {
      await NativeBridge.instance.openUsageAccess();
    } else if (p.id == 'allfiles') {
      await requestAllFilesAccess(); // opens the same Android page; the user can switch it off there
    } else {
      await openAppSettings();
    }
  }

  Widget _head(String t, String sub) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: Theme.of(context).colorScheme.primary)),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      );

  Widget _tile(_Perm p) {
    final cs = Theme.of(context).colorScheme;
    final pending = _offOnClose.contains(p.id);
    final on = (_on[p.id] ?? false) && !pending;
    return SwitchListTile(
      secondary: Icon(p.icon, color: cs.primary),
      title: Text(p.title),
      subtitle: Text(pending ? '${p.why}\nTurns off when Fyleon is closed.' : p.why),
      isThreeLine: true,
      value: on,
      onChanged: !_loaded
          ? null
          : (v) async {
              if (v) {
                setState(() => _offOnClose.remove(p.id));
                await _turnOn(p);
              } else {
                await _turnOff(p);
              }
            },
    );
  }

  Widget _always(IconData icon, String title, String why) => ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title),
        subtitle: Text(why),
        isThreeLine: true,
        trailing: const Icon(Icons.check_circle_rounded, color: Colors.green, size: 20),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Permissions')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text(
              'Fyleon asks only when a feature needs it. Here you can see every permission and switch each one on or off. Android always has the last word: it shows its own question when you switch one on.',
              style: TextStyle(fontSize: 13),
            ),
          ),
          _head('Asked when you use a feature', 'Switch off = Android takes it back.'),
          for (final p in _perms.where((p) => p.kind == _Kind.runtime)) _tile(p),
          _head('Special access', 'These open an Android page where you switch Fyleon on or off.'),
          for (final p in _perms.where((p) => p.kind == _Kind.special)) _tile(p),
          _head('Background audio', 'Needs the foreground-service and wake-lock permissions.'),
          SwitchListTile(
            secondary: Icon(Icons.headphones_rounded, color: Theme.of(context).colorScheme.primary),
            title: const Text('Keep playing in the background'),
            subtitle: const Text('Audio and video sound continue when you leave the app or lock the screen. Switch off to stop that.'),
            isThreeLine: true,
            value: ref.watch(backgroundPlayProvider),
            onChanged: (v) => ref.read(backgroundPlayProvider.notifier).set(v),
          ),
          _head('Always on', 'Android gives these when you install Fyleon. They cannot be switched off one by one.'),
          _always(Icons.public_rounded, 'Internet and network state', 'Loads ads, a small settings file, and the map picture of GPS Camera.'),
          _always(Icons.wifi_rounded, 'Wi-Fi state and multicast', 'Finds nearby devices for Fyleon Dash.'),
          _always(Icons.campaign_rounded, 'Advertising ID', 'Used by Google AdMob for ads. You can reset or delete it in Android Settings > Privacy > Ads.'),
          _always(Icons.delete_sweep_rounded, 'Ask Android to uninstall an app', 'Only when you pick an app to uninstall in the Apps screen.'),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, children: [
              OutlinedButton.icon(onPressed: () => openAppSettings(), icon: const Icon(Icons.settings_rounded), label: const Text('Android app settings')),
              OutlinedButton.icon(onPressed: () => openLegalUrl(context, LegalLinks.permissions), icon: const Icon(Icons.open_in_new_rounded), label: const Text('Permissions on the website')),
            ]),
          ),
        ],
      ),
    );
  }
}
