import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart' show openAppSettings;

import '../../core/remote/remote_settings.dart';
import 'gps_ads.dart';
import 'gps_banner.dart';
import 'gps_format.dart';
import 'gps_models.dart';
import 'gps_policy.dart';
import 'gps_prefs.dart';
import 'gps_review_screen.dart';
import 'gps_sensors.dart';
import 'gps_services.dart';
import 'gps_settings_screen.dart';
import 'stamp_composer.dart';
import 'stamp_editor_sheet.dart';
import 'stamp_renderer.dart';

enum _Flash { off, auto, on, torch }

extension on _Flash {
  FlashMode get mode => switch (this) {
        _Flash.off => FlashMode.off,
        _Flash.auto => FlashMode.auto,
        _Flash.on => FlashMode.always,
        _Flash.torch => FlashMode.torch,
      };

  IconData get icon => switch (this) {
        _Flash.off => Icons.flash_off_rounded,
        _Flash.auto => Icons.flash_auto_rounded,
        _Flash.on => Icons.flash_on_rounded,
        _Flash.torch => Icons.highlight_rounded,
      };

  String get label => switch (this) {
        _Flash.off => 'Flash off',
        _Flash.auto => 'Flash auto',
        _Flash.on => 'Flash on',
        _Flash.torch => 'Torch',
      };
}

/// The GPS Camera: live preview with the information stamp, tap to focus, pinch to zoom, timer, grid, level,
/// flash, exposure, AE/AF lock. Opens from the Files home tile, the home-screen widget and the app shortcut.
class GpsCameraScreen extends ConsumerStatefulWidget {
  const GpsCameraScreen({super.key});

  /// true while the camera screen is on screen (the home-screen widget must not open a second one).
  static bool isOpen = false;

  @override
  ConsumerState<GpsCameraScreen> createState() => _GpsCameraScreenState();
}

class _GpsCameraScreenState extends ConsumerState<GpsCameraScreen> with WidgetsBindingObserver {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  CameraController? _c;
  CameraLensDirection _dir = CameraLensDirection.back;
  bool _initializing = true;
  bool _askingLocation = false;
  bool _initBusy = false; // a start is running (the system permission question also makes the app 'inactive')
  String? _camError;
  bool _camNeedsSettings = false;
  bool _openedCounted = false;

  double _minZoom = 1, _maxZoom = 1, _zoom = 1, _baseZoom = 1;
  double _minExp = 0, _maxExp = 0, _exp = 0;
  bool _showExposure = false;
  _Flash _flash = _Flash.off;
  bool _locked = false;

  Offset? _focusAt;
  Timer? _focusTimer;

  int _countdown = 0;
  Timer? _cdTimer;
  bool _busy = false;
  String _busyText = 'Saving…';

  // data prefetched for the stamp
  AddressInfo? _address;
  double? _addrLat, _addrLon;
  bool _addrBusy = false;
  ui.Image? _map;
  double? _mapLat, _mapLon;
  bool _mapBusy = false;
  WeatherInfo? _weather;
  bool _weatherBusy = false;

  // stamp editing
  bool _editing = false;
  PersistentBottomSheetController? _sheet;
  StampSettings? _dragStart;
  Offset? _dragFocal;
  Size _frame = Size.zero;
  Rect _stampRect = Rect.zero;
  double _fullRatio = 16 / 9;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    GpsCameraScreen.isOpen = true;
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // one permission question at a time: camera first, then location
      await _initCamera();
      if (mounted) _startSensorsAndLocation();
    });
    // the logo comes back by itself when the reward hour ends
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    GpsCameraScreen.isOpen = false;
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _focusTimer?.cancel();
    _cdTimer?.cancel();
    _sheet?.close();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    _c?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && (_initBusy || _askingLocation)) return; // a permission question is open: keep going
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      // nothing runs in the background: camera, GPS and sensors stop
      _cdTimer?.cancel();
      _countdown = 0;
      final c = _c;
      _c = null;
      c?.dispose();
      ref.read(gpsLocationProvider.notifier).stop();
      ref.read(gpsSensorsProvider.notifier).stop();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed) {
      if (!_askingLocation) _startSensorsAndLocation();
      if (_c == null) _initCamera();
    }
  }

  Future<void> _startSensorsAndLocation() async {
    ref.read(gpsSensorsProvider.notifier).start(front: _dir == CameraLensDirection.front);
    _askingLocation = true;
    try {
      await ref.read(gpsLocationProvider.notifier).start();
    } finally {
      _askingLocation = false;
    }
  }

  // ------------------------------------------------------------------ camera

  Future<void> _initCamera() async {
    if (_initBusy) return;
    _initBusy = true;
    setState(() {
      _initializing = true;
      _camError = null;
      _camNeedsSettings = false;
    });
    final old = _c;
    _c = null;
    await old?.dispose();
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        if (mounted) setState(() => _camError = 'No camera found on this device.');
        return;
      }
      final desc = cams.firstWhere((d) => d.lensDirection == _dir, orElse: () => cams.first);
      final c = CameraController(desc, ResolutionPreset.max, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      await c.initialize();
      try {
        _minZoom = await c.getMinZoomLevel();
        _maxZoom = await c.getMaxZoomLevel();
      } catch (_) {
        _minZoom = _maxZoom = 1;
      }
      try {
        _minExp = await c.getMinExposureOffset();
        _maxExp = await c.getMaxExposureOffset();
      } catch (_) {
        _minExp = _maxExp = 0;
      }
      _zoom = _minZoom;
      _exp = 0;
      _locked = false;
      try {
        await c.setFlashMode(_dir == CameraLensDirection.back ? _flash.mode : FlashMode.off);
      } catch (_) {}
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _c = c);
      if (!_openedCounted) {
        _openedCounted = true;
        unawaited(ref.read(gpsAdTrackerProvider).onCameraOpened());
      }
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.code == 'CameraAccessDenied') {
          _camError = 'Fyleon needs the camera to take photos.';
        } else if (e.code == 'CameraAccessDeniedWithoutPrompt') {
          _camError = 'The camera permission is switched off for Fyleon.';
          _camNeedsSettings = true;
        } else if (e.code == 'CameraAccessRestricted') {
          _camError = 'The camera is restricted on this device.';
        } else {
          _camError = 'The camera could not start (${e.code}).';
        }
      });
    } catch (_) {
      if (mounted) setState(() => _camError = 'The camera could not start.');
    } finally {
      _initBusy = false;
      if (mounted) setState(() => _initializing = false);
    }
  }

  Future<void> _switchCamera() async {
    if (_busy) return;
    _dir = _dir == CameraLensDirection.back ? CameraLensDirection.front : CameraLensDirection.back;
    ref.read(gpsSensorsProvider.notifier).setFront(_dir == CameraLensDirection.front);
    await _initCamera();
  }

  Future<void> _cycleFlash() async {
    final c = _c;
    if (c == null || _dir == CameraLensDirection.front) return;
    final next = _Flash.values[(_flash.index + 1) % _Flash.values.length];
    try {
      await c.setFlashMode(next.mode);
      setState(() => _flash = next);
    } catch (_) {
      _toast('This camera has no flash.');
    }
  }

  Future<void> _setZoom(double z) async {
    final c = _c;
    if (c == null) return;
    final v = z.clamp(_minZoom, _maxZoom).toDouble();
    setState(() => _zoom = v);
    try {
      await c.setZoomLevel(v);
    } catch (_) {}
  }

  Future<void> _setExposure(double v) async {
    final c = _c;
    if (c == null) return;
    setState(() => _exp = v);
    try {
      await c.setExposureOffset(v);
    } catch (_) {}
  }

  Future<void> _toggleLock([bool? force]) async {
    final c = _c;
    if (c == null) return;
    final next = force ?? !_locked;
    try {
      await c.setFocusMode(next ? FocusMode.locked : FocusMode.auto);
      await c.setExposureMode(next ? ExposureMode.locked : ExposureMode.auto);
      setState(() => _locked = next);
      if (!next) setState(() => _focusAt = null);
    } catch (_) {
      _toast('Lock is not available on this camera.');
    }
  }

  /// Maps a touch point inside the frame to 0..1 coordinates of the camera picture (the picture is centre-cropped into the frame).
  Offset? _previewPoint(Offset p) {
    final c = _c;
    if (c == null || _frame.isEmpty) return null;
    final pw = _frame.width;
    final ph = _frame.width * c.value.aspectRatio;
    final k = math.max(_frame.width / pw, _frame.height / ph);
    final dw = pw * k;
    final dh = ph * k;
    final ox = (_frame.width - dw) / 2;
    final oy = (_frame.height - dh) / 2;
    final nx = ((p.dx - ox) / dw).clamp(0.0, 1.0);
    final ny = ((p.dy - oy) / dh).clamp(0.0, 1.0);
    return Offset(nx, ny);
  }

  Future<void> _focusTap(Offset p, {bool lock = false}) async {
    final c = _c;
    final pt = _previewPoint(p);
    if (c == null || pt == null) return;
    setState(() => _focusAt = p);
    _focusTimer?.cancel();
    if (!_locked && !lock) _focusTimer = Timer(const Duration(milliseconds: 1400), () => mounted ? setState(() => _focusAt = null) : null);
    try {
      if (_locked) await _toggleLock(false);
      await c.setFocusPoint(pt);
      await c.setExposurePoint(pt);
      if (lock) await _toggleLock(true);
    } catch (_) {}
  }

  // ------------------------------------------------------------------ stamp data

  void _refreshAux() {
    if (_busy || !mounted) return;
    final f = ref.read(gpsLocationProvider).effective;
    if (f == null) return;
    final s = ref.read(stampSettingsProvider);
    final remote = ref.read(remoteSettingsProvider);

    final wantAddress = s.has(StampField.place) || s.has(StampField.region) || s.has(StampField.address);
    if (wantAddress && !_addrBusy && (_addrLat == null || distanceMeters(_addrLat!, _addrLon!, f.lat, f.lon) > 40)) {
      _addrBusy = true;
      ref.read(addressServiceProvider).lookup(f.lat, f.lon).then((a) {
        _addrBusy = false;
        if (!mounted || a == null) return;
        setState(() {
          _address = a;
          _addrLat = f.lat;
          _addrLon = f.lon;
        });
      });
    }

    if (s.showMap && remote.gpsMapEnabled && !_mapBusy && (_mapLat == null || distanceMeters(_mapLat!, _mapLon!, f.lat, f.lon) > 15)) {
      _mapBusy = true;
      ref.read(mapTileServiceProvider).snapshot(f.lat, f.lon).then((img) {
        _mapBusy = false;
        if (!mounted || img == null) return;
        setState(() {
          _map = img;
          _mapLat = f.lat;
          _mapLon = f.lon;
        });
      });
    }

    if (remote.gpsWeatherEnabled && s.has(StampField.weather) && !_weatherBusy && (_weather == null || !_weather!.freshAt(DateTime.now()))) {
      _weatherBusy = true;
      ref.read(weatherServiceProvider).lookup(f.lat, f.lon).then((w) {
        _weatherBusy = false;
        if (!mounted || w == null) return;
        setState(() => _weather = w);
      });
    }
  }

  StampData _dataNow(DateTime t, LocationFix? fix, AddressInfo? address) => StampData(
        time: t,
        fix: fix,
        address: address,
        weather: ref.read(remoteSettingsProvider).gpsWeatherEnabled ? _weather : null,
        heading: ref.read(gpsSensorsProvider.notifier).heading,
      );

  // ------------------------------------------------------------------ shutter

  Future<void> _shutter() async {
    final c = _c;
    if (c == null || !c.value.isInitialized || _busy) return;
    if (_countdown > 0) {
      _cdTimer?.cancel();
      setState(() => _countdown = 0);
      return;
    }
    final secs = ref.read(gpsPrefsProvider).timerSeconds;
    if (secs <= 0) {
      await _capture();
      return;
    }
    setState(() => _countdown = secs);
    _cdTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_countdown <= 1) {
        t.cancel();
        setState(() => _countdown = 0);
        _capture();
      } else {
        setState(() => _countdown -= 1);
        if (ref.read(gpsPrefsProvider).haptic) HapticFeedback.selectionClick();
      }
    });
  }

  Future<void> _capture() async {
    final c = _c;
    if (c == null || !c.value.isInitialized || _busy) return;
    final prefs = ref.read(gpsPrefsProvider);
    if (prefs.haptic) HapticFeedback.mediumImpact();
    if (prefs.clickSound) SystemSound.play(SystemSoundType.click);
    setState(() {
      _busy = true;
      _busyText = 'Taking photo…';
    });
    String? shotPath;
    String? finalPath;
    try {
      final shotTime = DateTime.now();
      final xf = await c.takePicture();
      shotPath = xf.path;
      if (!mounted) return;
      setState(() => _busyText = 'Adding stamp…');

      final fix = ref.read(gpsLocationProvider).effective;
      final settings = ref.read(stampSettingsProvider);
      final remote = ref.read(remoteSettingsProvider);

      // address: use the prefetched one when it is for (nearly) this spot, else ask once more
      AddressInfo? address;
      final wantAddress = settings.has(StampField.place) || settings.has(StampField.region) || settings.has(StampField.address);
      if (fix != null && wantAddress) {
        if (_address != null && _addrLat != null && distanceMeters(_addrLat!, _addrLon!, fix.lat, fix.lon) < 150) {
          address = _address;
        } else {
          address = await ref.read(addressServiceProvider).lookup(fix.lat, fix.lon);
        }
      }

      // map picture (a fresh one only when the old one is far from here)
      ui.Image? map;
      if (fix != null && settings.showMap && remote.gpsMapEnabled) {
        if (_map != null && _mapLat != null && distanceMeters(_mapLat!, _mapLon!, fix.lat, fix.lon) < 60) {
          map = _map;
        } else {
          map = await ref.read(mapTileServiceProvider).snapshot(fix.lat, fix.lon);
          if (map != null && mounted) {
            setState(() {
              _map = map;
              _mapLat = fix.lat;
              _mapLon = fix.lon;
            });
          }
        }
      }

      final logoFree = LogoUnlock.isActive(ref.read(logoUnlockProvider), DateTime.now());
      final content = buildStampContent(_dataNow(shotTime, fix, address), settings, logoFree: logoFree);
      final logo = content.showLogo ? await ref.read(fyleonMarkProvider.future) : null;
      final tmp = await getTemporaryDirectory();

      final ratio = prefs.aspect.ratio ?? _fullRatio;
      final result = await composePhoto(
        sourcePath: shotPath,
        quality: prefs.quality,
        cropLongOverShort: ratio,
        drawStamp: true,
        content: content,
        settings: settings,
        outDir: tmp,
        map: settings.showMap ? map : null,
        logo: logo,
      );
      if (!mounted) return;

      if (result == null) {
        // the stamp could not be drawn (for example not enough memory for a very large photo)
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Could not add the stamp'),
            content: const Text('The photo is too large for the phone to process now. You can keep the photo WITHOUT the stamp, or take it again with the quality set to High or Balanced.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Discard')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Keep without stamp')),
            ],
          ),
        );
        if (ok != true) return;
        finalPath = shotPath;
      } else {
        finalPath = result.path;
      }

      setState(() => _busy = false);
      final outcome = await Navigator.of(context).push<ReviewOutcome>(
        MaterialPageRoute(
          builder: (_) => GpsReviewScreen(
            finalPath: finalPath!,
            originalPath: prefs.saveOriginal ? shotPath : null,
            takenAt: shotTime,
            fix: fix,
          ),
        ),
      );
      if (outcome == ReviewOutcome.saved) {
        // safe moment: the review is closed and nothing is being framed
        await ref.read(gpsAdTrackerProvider).showIfDue();
      }
    } catch (_) {
      if (mounted) _toast('The photo could not be taken. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
      // temporary files are not needed any more (the gallery has its own copy)
      for (final p in {shotPath, finalPath}) {
        if (p != null) {
          try {
            await File(p).delete();
          } catch (_) {}
        }
      }
    }
  }

  Future<void> _openLast() async {
    final p = ref.read(gpsPrefsProvider).lastPhotoPath;
    if (p.isEmpty || !File(p).existsSync()) return;
    await Navigator.of(context).push<ReviewOutcome>(
      MaterialPageRoute(builder: (_) => GpsReviewScreen(finalPath: p, takenAt: DateTime.now(), alreadySaved: true)),
    );
    if (mounted) await ref.read(gpsAdTrackerProvider).showIfDue();
  }

  // ------------------------------------------------------------------ stamp editor

  void _openEditor() {
    if (_editing || _busy) return;
    final st = _scaffoldKey.currentState;
    if (st == null) return;
    final ctl = st.showBottomSheet((ctx) => StampEditorSheet(onDone: _closeEditor), backgroundColor: Colors.transparent, elevation: 0);
    setState(() => _editing = true);
    _sheet = ctl;
    ctl.closed.then((_) {
      if (mounted) setState(() => _editing = false);
    });
  }

  void _closeEditor() => _sheet?.close();

  // ------------------------------------------------------------------ location sheet

  void _openLocationSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Consumer(builder: (ctx, ref, _) {
        final st = ref.watch(gpsLocationProvider);
        final ctl = ref.read(gpsLocationProvider.notifier);
        final chip = _chipFor(st, DateTime.now());
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [Icon(chip.icon, color: chip.color), const SizedBox(width: 8), Expanded(child: Text(chip.text, style: const TextStyle(fontWeight: FontWeight.w700)))]),
                const SizedBox(height: 4),
                Text(
                  st.effective == null ? 'No position is printed on the photo until one is known. Nothing is invented.' : formatCoordinates(st.effective!.lat, st.effective!.lon, CoordFormat.decimal),
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      ctl.start();
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Try again'),
                  ),
                  if (st.status == GpsStatus.permissionBlocked)
                    FilledButton.tonalIcon(onPressed: ctl.openAppSettings, icon: const Icon(Icons.settings_rounded), label: const Text('App settings')),
                  if (st.status == GpsStatus.serviceOff)
                    FilledButton.tonalIcon(onPressed: ctl.openLocationSettings, icon: const Icon(Icons.location_on_rounded), label: const Text('Turn location on')),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _manualDialog();
                    },
                    icon: const Icon(Icons.edit_location_alt_rounded),
                    label: const Text('Enter location'),
                  ),
                  if (st.manual != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        ctl.clearManual();
                        Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.gps_fixed_rounded),
                      label: const Text('Use phone GPS'),
                    ),
                ]),
              ],
            ),
          ),
        );
      }),
    );
  }

  Future<void> _manualDialog() async {
    final lat = TextEditingController();
    final lon = TextEditingController();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Enter location'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('For places without GPS. The photo is marked "Manual location".', style: TextStyle(fontSize: 13)),
              const SizedBox(height: 10),
              TextField(controller: lat, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: 'Latitude (e.g. 23.0225)', isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: lon, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: 'Longitude (e.g. 72.5714)', isDense: true)),
              if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: Colors.red, fontSize: 12.5))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final a = parseCoordinate(lat.text, isLat: true);
                final b = parseCoordinate(lon.text, isLat: false);
                if (a == null || b == null) {
                  setD(() => err = 'Latitude must be -90..90 and longitude -180..180.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Use'),
            ),
          ],
        ),
      ),
    );
    final a = parseCoordinate(lat.text, isLat: true);
    final b = parseCoordinate(lon.text, isLat: false);
    lat.dispose();
    lon.dispose();
    if (ok == true && a != null && b != null) {
      ref.read(gpsLocationProvider.notifier).setManual(a, b);
    }
  }

  ({String text, IconData icon, Color color}) _chipFor(GpsLocState st, DateTime now) {
    const green = Color(0xFF66BB6A), amber = Color(0xFFFFB74D), red = Color(0xFFEF5350);
    final f = st.effective;
    switch (st.status) {
      case GpsStatus.needPermission:
        return (text: 'Location permission needed', icon: Icons.location_disabled_rounded, color: amber);
      case GpsStatus.permissionBlocked:
        return (text: 'Location permission is off', icon: Icons.location_disabled_rounded, color: red);
      case GpsStatus.serviceOff:
        return (text: 'Location is switched off', icon: Icons.location_off_rounded, color: red);
      default:
        break;
    }
    if (f == null) {
      return st.status == GpsStatus.unavailable
          ? (text: 'No location yet', icon: Icons.location_searching_rounded, color: amber)
          : (text: 'Getting location…', icon: Icons.location_searching_rounded, color: amber);
    }
    switch (f.kind(now)) {
      case FixKind.manual:
        return (text: 'Manual location', icon: Icons.edit_location_alt_rounded, color: Colors.lightBlueAccent);
      case FixKind.older:
        return (text: 'Last known (${formatAge(f.age(now))} old)', icon: Icons.history_rounded, color: amber);
      case FixKind.live:
        final acc = f.accuracy;
        if (acc == null) return (text: 'GPS', icon: Icons.gps_fixed_rounded, color: green);
        final cls = accuracyClass(acc);
        return (text: 'GPS ${formatAccuracy(acc)}', icon: Icons.gps_fixed_rounded, color: cls == AccuracyClass.good ? green : (cls == AccuracyClass.fair ? amber : red));
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    ref.listen<GpsLocState>(gpsLocationProvider, (_, __) => _refreshAux());
    ref.listen<StampSettings>(stampSettingsProvider, (_, __) => _refreshAux());
    final prefs = ref.watch(gpsPrefsProvider);
    final screenH = MediaQuery.of(context).size.height;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: _editing ? screenH * 0.5 : 0),
          child: Column(
            children: [
              _topBar(prefs),
              Expanded(child: _frameArea(prefs)),
              if (!_editing) ...[
                _toolRow(),
                _controls(prefs),
                const GpsBanner(),
                SizedBox(height: MediaQuery.of(context).padding.bottom),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar(GpsCamPrefs prefs) {
    final back = _dir == CameraLensDirection.back;
    Widget btn(IconData icon, String tip, VoidCallback? onTap, {bool on = false, String? badge}) => IconButton(
          onPressed: onTap,
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          icon: Stack(clipBehavior: Clip.none, children: [
            Icon(icon, color: on ? Colors.amberAccent : Colors.white, size: 24),
            if (badge != null) Positioned(right: -8, top: -6, child: Text(badge, style: const TextStyle(color: Colors.amberAccent, fontSize: 10, fontWeight: FontWeight.w800))),
          ]),
        );
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
          const Spacer(),
          btn(_flash.icon, _flash.label, back ? _cycleFlash : null, on: _flash != _Flash.off && back),
          btn(Icons.timer_rounded, 'Timer', () {
            final next = const [0, 3, 5, 10][(const [0, 3, 5, 10].indexOf(prefs.timerSeconds) + 1) % 4];
            ref.read(gpsPrefsProvider.notifier).update(prefs.copyWith(timerSeconds: next));
          }, on: prefs.timerSeconds > 0, badge: prefs.timerSeconds > 0 ? '${prefs.timerSeconds}s' : null),
          TextButton(
            onPressed: () {
              final next = AspectChoice.values[(prefs.aspect.index + 1) % AspectChoice.values.length];
              ref.read(gpsPrefsProvider.notifier).update(prefs.copyWith(aspect: next));
            },
            style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(40, 40), padding: const EdgeInsets.symmetric(horizontal: 6)),
            child: Text(prefs.aspect.label, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          btn(Icons.grid_3x3_rounded, 'Grid', () => ref.read(gpsPrefsProvider.notifier).update(prefs.copyWith(grid: !prefs.grid)), on: prefs.grid),
          btn(Icons.straighten_rounded, 'Level', () => ref.read(gpsPrefsProvider.notifier).update(prefs.copyWith(level: !prefs.level)), on: prefs.level),
          btn(Icons.settings_rounded, 'GPS Camera settings', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GpsSettingsScreen()))),
        ],
      ),
    );
  }

  Widget _frameArea(GpsCamPrefs prefs) {
    return LayoutBuilder(builder: (ctx, bc) {
      final maxW = bc.maxWidth, maxH = bc.maxHeight;
      if (maxW <= 0 || maxH <= 0) return const SizedBox.shrink();
      _fullRatio = maxH / maxW;
      final ratio = prefs.aspect.ratio ?? _fullRatio;
      var fw = maxW;
      var fh = maxW * ratio;
      if (fh > maxH) {
        fh = maxH;
        fw = maxH / ratio;
      }
      _frame = Size(fw, fh);
      return Center(child: SizedBox(width: fw, height: fh, child: _frameStack(prefs)));
    });
  }

  Widget _frameStack(GpsCamPrefs prefs) {
    final c = _c;
    final sensors = ref.watch(gpsSensorsProvider);
    final loc = ref.watch(gpsLocationProvider);
    final settings = ref.watch(stampSettingsProvider);
    final unlock = ref.watch(logoUnlockProvider);
    final logoImg = ref.watch(fyleonMarkProvider).valueOrNull;
    final now = DateTime.now();

    if (_camError != null) return _cameraError();
    if (c == null || !c.value.isInitialized) {
      return const ColoredBox(color: Color(0xFF111111), child: Center(child: CircularProgressIndicator()));
    }

    // the stamp exactly as it will be on the photo
    final content = buildStampContent(_dataNow(now, loc.effective, _address), settings, logoFree: LogoUnlock.isActive(unlock, now));
    final painter = StampPainter(content: content, settings: settings, map: settings.showMap ? _map : null, logo: content.showLogo ? logoImg : null);
    _stampRect = painter.isEmpty ? Rect.zero : stampRect(photo: _frame, designSize: painter.designSize, s: settings);

    final chip = _chipFor(loc, now);
    final tilt = sensors.tilt;
    final heading = sensors.heading;

    return ClipRect(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          if (_busy) return;
          if (!_editing && _stampRect != Rect.zero && _stampRect.contains(d.localPosition)) {
            _openEditor();
          } else if (!_editing) {
            _focusTap(d.localPosition);
          }
        },
        onLongPressStart: (d) {
          if (!_editing && !_busy) _focusTap(d.localPosition, lock: true);
        },
        onScaleStart: (d) {
          _baseZoom = _zoom;
          _dragStart = ref.read(stampSettingsProvider);
          _dragFocal = d.localFocalPoint;
        },
        onScaleUpdate: (d) {
          if (_busy) return;
          if (_editing) {
            final s0 = _dragStart;
            final f0 = _dragFocal;
            if (s0 == null || f0 == null) return;
            if (d.pointerCount >= 2) {
              ref.read(stampSettingsProvider.notifier).update(s0.copyWith(widthFrac: (s0.widthFrac * d.scale).clamp(0.3, 0.98)), save: false);
            } else {
              final freeW = _frame.width - _stampRect.width - 2 * 0.02 * _frame.width;
              final freeH = _frame.height - _stampRect.height - 2 * 0.02 * _frame.width;
              final dx = d.localFocalPoint.dx - f0.dx;
              final dy = d.localFocalPoint.dy - f0.dy;
              ref.read(stampSettingsProvider.notifier).update(
                    s0.copyWith(
                      posX: freeW > 1 ? (s0.posX + dx / freeW).clamp(0.0, 1.0) : s0.posX,
                      posY: freeH > 1 ? (s0.posY + dy / freeH).clamp(0.0, 1.0) : s0.posY,
                    ),
                    save: false,
                  );
            }
          } else if (d.pointerCount >= 2) {
            _setZoom(_baseZoom * d.scale);
          }
        },
        onScaleEnd: (_) {
          if (_editing) ref.read(stampSettingsProvider.notifier).commit();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(width: _frame.width, height: _frame.width * c.value.aspectRatio, child: CameraPreview(c)),
            ),
            if (prefs.grid) IgnorePointer(child: CustomPaint(painter: _GridPainter())),
            if (!painter.isEmpty) IgnorePointer(child: CustomPaint(painter: StampPreviewPainter(painter, settings))),
            if (prefs.level && tilt != null) IgnorePointer(child: _LevelLine(tilt: tilt)),
            if (_focusAt != null)
              Positioned(
                left: _focusAt!.dx - 30,
                top: _focusAt!.dy - 30,
                child: IgnorePointer(
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(border: Border.all(color: Colors.amberAccent, width: 2), borderRadius: BorderRadius.circular(10)),
                    child: _locked ? const Center(child: Text('AE/AF\nLOCK', textAlign: TextAlign.center, style: TextStyle(color: Colors.amberAccent, fontSize: 9, fontWeight: FontWeight.w800))) : null,
                  ),
                ),
              ),
            Positioned(
              left: 8,
              top: 8,
              child: GestureDetector(
                onTap: _openLocationSheet,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(14)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(chip.icon, size: 14, color: chip.color),
                    const SizedBox(width: 5),
                    Text(chip.text, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: IgnorePointer(
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (_maxZoom - _minZoom > 0.05) _pill('${_zoom.toStringAsFixed(1)}×'),
                  if (heading != null) _pill('${heading.round() % 360}° ${compassName(heading)}'),
                ]),
              ),
            ),
            if (_showExposure && _maxExp - _minExp > 0.01)
              Positioned(
                right: 4,
                top: 70,
                bottom: 70,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: SizedBox(width: 200, child: Slider(value: _exp.clamp(_minExp, _maxExp).toDouble(), min: _minExp, max: _maxExp, onChanged: _setExposure)),
                ),
              ),
            if (_countdown > 0)
              IgnorePointer(child: Center(child: Text('$_countdown', style: const TextStyle(color: Colors.white, fontSize: 96, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 12, color: Colors.black87)])))),
            if (_busy)
              Container(
                color: Colors.black45,
                alignment: Alignment.center,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(_busyText, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                ]),
              ),
          ],
        ),
      ),
    );
  }

  Widget _pill(String t) => Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
        child: Text(t, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
      );

  Widget _cameraError() => ColoredBox(
        color: const Color(0xFF111111),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.no_photography_rounded, color: Colors.white54, size: 56),
              const SizedBox(height: 12),
              Text(_camError ?? '', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15)),
              const SizedBox(height: 16),
              if (_camNeedsSettings)
                FilledButton.icon(onPressed: () => openAppSettings(), icon: const Icon(Icons.settings_rounded), label: const Text('Open app settings'))
              else
                FilledButton.icon(onPressed: _initCamera, icon: const Icon(Icons.camera_alt_rounded), label: const Text('Allow camera')),
              if (!_camNeedsSettings)
                TextButton(onPressed: () => openAppSettings(), child: const Text('Open app settings')),
            ]),
          ),
        ),
      );

  Widget _toolRow() {
    final zoomable = _maxZoom - _minZoom > 0.05;
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          IconButton(
            onPressed: _c == null ? null : () => setState(() => _showExposure = !_showExposure),
            tooltip: 'Exposure',
            icon: Icon(Icons.wb_sunny_rounded, color: _showExposure ? Colors.amberAccent : Colors.white),
          ),
          IconButton(
            onPressed: _c == null ? null : () => _toggleLock(),
            tooltip: 'Lock exposure and focus',
            icon: Icon(_locked ? Icons.lock_rounded : Icons.lock_open_rounded, color: _locked ? Colors.amberAccent : Colors.white),
          ),
          Expanded(
            child: zoomable
                ? Slider(value: _zoom.clamp(_minZoom, _maxZoom).toDouble(), min: _minZoom, max: _maxZoom, onChanged: _setZoom)
                : const SizedBox.shrink(),
          ),
          IconButton(onPressed: _c == null ? null : _openEditor, tooltip: 'Stamp design', icon: const Icon(Icons.dashboard_customize_rounded, color: Colors.white)),
        ],
      ),
    );
  }

  Widget _controls(GpsCamPrefs prefs) {
    final last = prefs.lastPhotoPath;
    final hasLast = last.isNotEmpty && File(last).existsSync();
    return SizedBox(
      height: 92,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          GestureDetector(
            onTap: hasLast ? _openLast : null,
            child: Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white54, width: 1.5), color: Colors.white10),
              clipBehavior: Clip.antiAlias,
              child: hasLast ? Image.file(File(last), fit: BoxFit.cover, cacheWidth: 160, errorBuilder: (_, __, ___) => const Icon(Icons.photo_rounded, color: Colors.white38)) : const Icon(Icons.photo_rounded, color: Colors.white38),
            ),
          ),
          GestureDetector(
            onTap: _shutter,
            child: Container(
              width: 74,
              height: 74,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
              child: Container(
                decoration: BoxDecoration(shape: BoxShape.circle, color: _countdown > 0 ? Colors.redAccent : Colors.white),
                alignment: Alignment.center,
                child: _countdown > 0 ? const Icon(Icons.close_rounded, color: Colors.white) : null,
              ),
            ),
          ),
          IconButton.filledTonal(
            onPressed: _initializing || _busy ? null : _switchCamera,
            icon: const Icon(Icons.flip_camera_android_rounded),
            iconSize: 28,
            tooltip: 'Switch camera',
          ),
        ],
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(Offset(size.width * i / 3, 0), Offset(size.width * i / 3, size.height), p);
      canvas.drawLine(Offset(0, size.height * i / 3), Offset(size.width, size.height * i / 3), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Horizon line: turns against the phone's tilt, green when level.
class _LevelLine extends StatelessWidget {
  const _LevelLine({required this.tilt});

  final double tilt;

  @override
  Widget build(BuildContext context) {
    final level = tilt.abs() < 1.0;
    final color = level ? Colors.greenAccent : Colors.white;
    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(width: 36, height: 2, color: color.withValues(alpha: 0.5)),
          Transform.rotate(angle: -tilt * math.pi / 180, child: Container(width: 150, height: 2, color: color)),
        ],
      ),
    );
  }
}
