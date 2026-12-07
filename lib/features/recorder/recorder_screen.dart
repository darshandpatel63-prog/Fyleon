import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../../core/native/native_bridge.dart';
import '../../core/remote/remote_settings.dart';
import '../../core/storage/prefs.dart';
import '../../core/utils/format.dart';
import '../../core/utils/platform_utils.dart';
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/bottom_safe.dart';
import '../ads/banner_ad_widget.dart';
import '../files/application/browse_controller.dart';
import '../files/application/collections_providers.dart';
import '../files/domain/file_item.dart';
import '../editor/audio_editor_screen.dart';
import '../music/music_logic.dart';
import '../music/music_player_screen.dart';
import '../music/music_prefs.dart';
import '../viewer/audio_engine.dart';
import 'recorder_logic.dart';

/// Session 25: Voice Recorder v1 (the home-screen widget opens this screen).
/// Honest scope of v1:
/// - recording works while Fyleon is open on the screen. When the app is left it PAUSES by itself (a recording service with an
///   ongoing notification comes in the recorder phase). Android shows its own microphone indicator; Fyleon never hides it.
/// - nothing is uploaded; files stay on this phone in Recordings/Fyleon (or the app folder when Android does not allow that).
/// - a recording is written to a hidden working file and renamed when stopped, so a crash never leaves a broken file in the list.
class RecorderScreen extends ConsumerStatefulWidget {
  const RecorderScreen({super.key});

  @override
  ConsumerState<RecorderScreen> createState() => _RecorderScreenState();
}

enum _Rec { idle, recording, paused }

class _RecorderScreenState extends ConsumerState<RecorderScreen> with WidgetsBindingObserver {
  static const _profileKey = 'recorder_profile_v1';
  static const _customKey = 'recorder_custom_v1';
  static const _deviceKey = 'recorder_device_v1';

  final AudioRecorder _rec = AudioRecorder();
  _Rec _state = _Rec.idle;
  RecordProfile _profile = recordProfiles[1];
  final Set<String> _supported = {};
  Timer? _tick;
  StreamSubscription<Amplitude>? _ampSub;
  final Stopwatch _clock = Stopwatch();
  List<double> _levels = const [];
  String? _workingPath;
  String? _error;
  String? _note;
  List<FileItem> _files = const [];
  bool _loadingFiles = true;
  Future<void> _savingOnExit = Future<void>.value();
  bool _serviceOn = false; // the foreground service (notification) is running: recording continues in the background
  StreamSubscription<String>? _ctlSub;
  List<File> _interrupted = const [];
  CustomRecordProfile _custom = const CustomRecordProfile();
  List<InputDevice> _devices = const [];
  String? _deviceId; // null = the phone's default microphone
  int? _freeBytes; // free space where the recordings are saved (null = unknown)
  bool _checkingSpace = false;
  int _ticks = 0;
  String? _stoppedReason;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final prefs = ref.read(sharedPrefsProvider);
    _custom = CustomRecordProfile.decode(prefs.getString(_customKey));
    final savedId = prefs.getString(_profileKey);
    _profile = savedId == 'custom' ? _custom.toProfile() : profileById(savedId);
    _deviceId = prefs.getString(_deviceKey);
    _checkEncoders();
    _loadFiles();
    // buttons of the recording notification
    _ctlSub = NativeBridge.instance.onRecControl.listen((cmd) {
      if (!mounted) return;
      if (cmd == 'pause' && _state == _Rec.recording) _pause();
      if (cmd == 'resume' && _state == _Rec.paused) _resume();
      if (cmd == 'stop' && _state != _Rec.idle) _finish();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ctlSub?.cancel();
    _tick?.cancel();
    _ampSub?.cancel();
    if (_state != _Rec.idle) {
      // leaving the screen while recording: keep what was recorded (stop + rename), never lose it
      _savingOnExit = _finish(silent: true);
    }
    NativeBridge.instance.keepScreenOn(false);
    if (_state != _Rec.idle) {
      // dispose the recorder only after the recording was stopped and saved
      unawaited(_savingOnExit.whenComplete(_rec.dispose));
    } else {
      _rec.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // v1 has no recording service: the app must not pretend to record in the background
    if (!_serviceOn && (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) && _state == _Rec.recording) {
      _pause(auto: true);
    }
  }

  /// The microphones Android offers right now (built-in, headset, USB ...).
  Future<void> _refreshDevices() async {
    try {
      final list = await _rec.listInputDevices();
      if (mounted) setState(() => _devices = list);
    } catch (_) {}
  }

  Future<void> _checkEncoders() async {
    // only profiles this phone can really record are offered (blueprint 6.5.2)
    for (final fmt in {'aac': AudioEncoder.aacLc, 'wav': AudioEncoder.wav}.entries) {
      try {
        if (await _rec.isEncoderSupported(fmt.value)) _supported.add(fmt.key);
      } catch (_) {}
    }
    if (_supported.isEmpty) _supported.add('aac'); // let the real start() report a clear error
    await _refreshDevices();
    if (!_supported.contains(_profile.format)) _profile = recordProfiles.firstWhere((x) => _supported.contains(x.format));
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------------ storage

  Future<Directory> _recordingsDir() async {
    if (isAndroid) {
      try {
        final roots = storageRoots();
        if (roots.isNotEmpty) {
          final internal = roots.firstWhere((r) => r.label.startsWith('Internal') || r.label == 'Home', orElse: () => roots.first);
          final d = Directory(p.join(internal.path, 'Recordings', 'Fyleon'));
          await d.create(recursive: true);
          final probe = File(p.join(d.path, '.write_test'));
          await probe.writeAsString('x');
          await probe.delete();
          return d;
        }
      } catch (_) {}
    }
    final base = await getApplicationDocumentsDirectory();
    final d = Directory(p.join(base.path, 'Recordings'));
    await d.create(recursive: true);
    return d;
  }

  Future<void> _refreshSpace([Directory? dir]) async {
    try {
      final d = dir ?? await _recordingsDir();
      final info = await NativeBridge.instance.storageInfo(d.path);
      if (mounted) setState(() => _freeBytes = info?.free);
    } catch (_) {}
  }

  Future<void> _loadFiles() async {
    try {
      final d = await _recordingsDir();
      unawaited(_refreshSpace(d));
      final out = <FileItem>[];
      final broken = <File>[];
      await for (final e in d.list(followLinks: false)) {
        if (e is! File) continue;
        final name = p.basename(e.path);
        if (name.startsWith('.')) {
          // a hidden working file that is not the one being recorded now = an interrupted recording
          if (isWorkingFileName(name) && e.path != _workingPath && _state == _Rec.idle && e.lengthSync() > 0) broken.add(e);
          continue;
        }
        final it = FileItem.tryFromPath(e.path);
        if (it != null && (it.ext == 'm4a' || it.ext == 'wav')) out.add(it);
      }
      final stats = ref.read(musicStatsProvider);
      DateTime when(FileItem f) => addedTimeOf(f, stats.of(f.path), DateTime.now()).time ?? f.modified;
      out.sort((a, b) => when(b).compareTo(when(a)));
      if (mounted) {
        setState(() {
          _files = out;
          _interrupted = broken;
          _loadingFiles = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingFiles = false);
    }
  }

  // ------------------------------------------------------------------ recording

  Future<void> _start() async {
    setState(() {
      _error = null;
      _note = null;
    });
    // free space first: a recording needs room, and a full phone must not lose it
    await _refreshSpace();
    final free = _freeBytes;
    if (free != null && storageLevel(free) == StorageLevel.critical) {
      if (mounted) setState(() => _error = 'Not enough free space on this phone (less than 50 MB). Free some space and try again.');
      return;
    }
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      if (!mounted) return;
      setState(() => _error = status.isPermanentlyDenied
          ? 'The microphone is switched off for Fyleon. Turn it on in Android Settings > Apps > Fyleon > Permissions.'
          : 'Fyleon needs the microphone to record your voice. Nothing is recorded without your tap.');
      return;
    }
    try {
      final dir = await _recordingsDir();
      final now = DateTime.now();
      final path = p.join(dir.path, workingFileName(now, _profile.extension));
      final config = RecordConfig(
        encoder: _profile.format == 'wav' ? AudioEncoder.wav : AudioEncoder.aacLc,
        sampleRate: _profile.sampleRate,
        numChannels: _profile.channels,
        bitRate: _profile.bitRate == 0 ? 128000 : _profile.bitRate,
        device: _devices.where((d) => d.id == _deviceId).isEmpty ? null : _devices.firstWhere((d) => d.id == _deviceId),
      );
      // the music must not keep playing into the recording
      await AudioEngine.instance.player.pause();
      // Android 13+ needs the notification permission to SHOW the "Recording" notification (recording works without it)
      await AudioEngine.instance.ensureNotificationPermission();
      _serviceOn = await NativeBridge.instance.recServiceStart();
      if (_serviceOn) {
        // make sure the service really came up (Android can refuse it): only then may the recording go on in the background
        await Future<void>.delayed(const Duration(milliseconds: 400));
        _serviceOn = await NativeBridge.instance.recServiceState(false);
      }
      try {
        await _rec.start(config, path: path);
      } catch (e) {
        if (_serviceOn) await NativeBridge.instance.recServiceStop();
        _serviceOn = false;
        rethrow;
      }
      _workingPath = path;
      _clock
        ..reset()
        ..start();
      _levels = const [];
      _ampSub?.cancel();
      _ampSub = _rec.onAmplitudeChanged(const Duration(milliseconds: 120)).listen((a) {
        if (mounted && _state == _Rec.recording) setState(() => _levels = pushLevel(_levels, levelFromDb(a.current)));
      });
      _tick?.cancel();
      _ticks = 0;
      _stoppedReason = null;
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (!mounted) return;
        if (_state == _Rec.recording) setState(() {});
        // every 5 seconds: is there still room? (also while paused, other apps may fill the phone)
        if (++_ticks % 20 == 0) _guardSpace();
      });
      NativeBridge.instance.keepScreenOn(true);
      if (mounted) setState(() => _state = _Rec.recording);
    } catch (e) {
      if (mounted) setState(() => _error = 'Recording could not start on this phone.\n$e');
    }
  }

  /// Stops and saves the recording when the phone is almost full (what was recorded so far is kept).
  Future<void> _guardSpace() async {
    if (_checkingSpace || _state == _Rec.idle) return;
    _checkingSpace = true;
    try {
      await _refreshSpace();
      final free = _freeBytes;
      if (free != null && storageLevel(free) == StorageLevel.critical && _state != _Rec.idle) {
        _stoppedReason = 'Recording stopped because the phone is almost out of space. What was recorded is saved.';
        await _finish();
      }
    } finally {
      _checkingSpace = false;
    }
  }

  Future<void> _pause({bool auto = false}) async {
    try {
      await _rec.pause();
      _clock.stop();
      if (_serviceOn) await NativeBridge.instance.recServiceState(true);
      if (mounted) {
        setState(() {
          _state = _Rec.paused;
          if (auto) _note = 'Paused because Fyleon was left. Come back and tap Resume.';
        });
      }
    } catch (_) {}
  }

  Future<void> _resume() async {
    try {
      await _rec.resume();
      _clock.start();
      if (_serviceOn) await NativeBridge.instance.recServiceState(false);
      if (mounted) {
        setState(() {
          _state = _Rec.recording;
          _note = null;
        });
      }
    } catch (_) {}
  }

  /// Stops, renames the working file to its real name and remembers the real recording time.
  Future<void> _finish({bool silent = false}) async {
    _tick?.cancel();
    _ampSub?.cancel();
    _clock.stop();
    final started = _clock.elapsed;
    String? out;
    try {
      out = await _rec.stop() ?? _workingPath;
    } catch (_) {
      out = _workingPath;
    }
    _state = _Rec.idle;
    NativeBridge.instance.keepScreenOn(false);
    if (_serviceOn) {
      _serviceOn = false;
      await NativeBridge.instance.recServiceStop();
    }
    String? finalPath;
    if (out != null && File(out).existsSync() && File(out).lengthSync() > 0) {
      try {
        final dir = File(out).parent.path;
        var target = p.join(dir, recordingFileName(DateTime.now(), _profile.extension));
        var n = 1;
        while (File(target).existsSync()) {
          target = p.join(dir, recordingFileName(DateTime.now(), _profile.extension).replaceFirst('.${_profile.extension}', ' ($n).${_profile.extension}'));
          n++;
        }
        await File(out).rename(target);
        finalPath = target;
      } catch (_) {
        finalPath = out;
      }
      // the real time of the recording (the screen may already be closing: never let this break the saved file)
      try {
        await ref.read(musicStatsProvider.notifier).stamp(finalPath, TimeSource.fyleonRecording);
      } catch (_) {}
      try {
        await NativeBridge.instance.scanFiles([finalPath]);
      } catch (_) {}
    } else if (out != null) {
      try {
        File(out).deleteSync();
      } catch (_) {}
    }
    _workingPath = null;
    if (!mounted) return;
    if (!silent) {
      setState(() {
        _levels = const [];
        _note = _stoppedReason ?? (finalPath == null ? 'Nothing was recorded.' : 'Saved: ${p.basename(finalPath)} (${recordClock(started)})');
      });
    }
    await _loadFiles();
    ref.invalidate(storageScanProvider);
  }

  Future<void> _discard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard this recording?'),
        content: const Text('What was recorded so far will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep recording')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Discard')),
        ],
      ),
    );
    if (ok != true) return;
    _tick?.cancel();
    _ampSub?.cancel();
    _clock.stop();
    try {
      await _rec.cancel();
    } catch (_) {}
    NativeBridge.instance.keepScreenOn(false);
    if (_serviceOn) {
      _serviceOn = false;
      await NativeBridge.instance.recServiceStop();
    }
    if (mounted) {
      setState(() {
        _state = _Rec.idle;
        _levels = const [];
        _note = 'Recording discarded.';
      });
    }
  }

  Widget _customEditor(ColorScheme scheme, bool busy) {
    final c = _custom;
    final advice = c.advice();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Format', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
          Wrap(spacing: 8, children: [
            for (final f in const ['aac', 'wav'])
              if (_supported.contains(f))
                ChoiceChip(label: Text(f == 'aac' ? 'AAC (small)' : 'WAV (large)'), selected: c.format == f, onSelected: busy ? null : (_) => _setCustom(c.copyWith(format: f))),
          ]),
          const SizedBox(height: 6),
          Text('Sample rate', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
          Wrap(spacing: 8, children: [
            for (final r in CustomRecordProfile.sampleRates)
              ChoiceChip(label: Text('${r % 1000 == 0 ? r ~/ 1000 : (r / 1000).toStringAsFixed(2)} kHz'), selected: c.sampleRate == r, onSelected: busy ? null : (_) => _setCustom(c.copyWith(sampleRate: r))),
          ]),
          const SizedBox(height: 6),
          Text('Channels', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
          Wrap(spacing: 8, children: [
            ChoiceChip(label: const Text('Mono'), selected: c.channels == 1, onSelected: busy ? null : (_) => _setCustom(c.copyWith(channels: 1))),
            ChoiceChip(label: const Text('Stereo'), selected: c.channels == 2, onSelected: busy ? null : (_) => _setCustom(c.copyWith(channels: 2))),
          ]),
          if (c.format == 'aac') ...[
            const SizedBox(height: 6),
            Text('Bit rate', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
            Wrap(spacing: 8, children: [
              for (final b in CustomRecordProfile.bitRates)
                ChoiceChip(label: Text('${b ~/ 1000} kbps'), selected: c.bitRate == b, onSelected: busy ? null : (_) => _setCustom(c.copyWith(bitRate: b))),
            ]),
          ],
          if (advice != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(advice, style: TextStyle(color: scheme.error, fontSize: 12))),
        ],
      ),
    );
  }

  /// Which microphone to use (built-in, headset, USB ...). The list is what Android reports right now.
  Widget _micPicker(ColorScheme scheme, bool busy) {
    final known = _devices.any((d) => d.id == _deviceId);
    return Row(
      children: [
        Icon(Icons.mic_none_rounded, color: scheme.onSurfaceVariant, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: DropdownButton<String?>(
            isExpanded: true,
            value: known ? _deviceId : null,
            hint: const Text('Phone microphone (default)'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Phone microphone (default)')),
              for (final d in _devices) DropdownMenuItem<String?>(value: d.id, child: Text(d.label.isEmpty ? 'Microphone ${d.id}' : d.label, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: busy ? null : _pickDevice,
          ),
        ),
        IconButton(tooltip: 'Look for microphones again', icon: const Icon(Icons.refresh_rounded), onPressed: busy ? null : _refreshDevices),
      ],
    );
  }

  /// Interrupted recordings (the app was closed or the phone switched off while recording).
  Widget _interruptedCard(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: scheme.tertiaryContainer, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.healing_rounded, color: scheme.onTertiaryContainer),
              const SizedBox(width: 10),
              Expanded(child: Text('Interrupted recording${_interrupted.length == 1 ? '' : 's'} found', style: TextStyle(fontWeight: FontWeight.w800, color: scheme.onTertiaryContainer))),
            ]),
            const SizedBox(height: 6),
            Text('These were not finished properly. Recovering keeps what was written; a file cut off like this may not play on every phone.',
                style: TextStyle(color: scheme.onTertiaryContainer, fontSize: 12.5)),
            for (final f in _interrupted)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${dateTimeLabel(workingStartTime(p.basename(f.path)), DateTime.now())} · ${formatSize(f.lengthSync())}',
                        style: TextStyle(color: scheme.onTertiaryContainer, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(onPressed: () => _recover(f), child: const Text('Recover')),
                    TextButton(onPressed: () => _dropInterrupted(f), child: const Text('Delete')),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _recover(File f) async {
    final name = p.basename(f.path);
    final started = workingStartTime(name) ?? DateTime.now();
    final ext = workingExtension(name);
    try {
      var target = p.join(f.parent.path, recoveredFileName(started, ext));
      var n = 1;
      while (File(target).existsSync()) {
        target = p.join(f.parent.path, recoveredFileName(started, ext).replaceFirst('.$ext', ' ($n).$ext'));
        n++;
      }
      await f.rename(target);
      await ref.read(musicStatsProvider.notifier).stamp(target, TimeSource.fyleonRecording);
      try {
        await NativeBridge.instance.scanFiles([target]);
      } catch (_) {}
      if (mounted) setState(() => _note = 'Recovered: ${p.basename(target)}');
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not recover this file.\n$e');
    }
    await _loadFiles();
    ref.invalidate(storageScanProvider);
  }

  Future<void> _dropInterrupted(File f) async {
    try {
      await f.delete();
    } catch (_) {}
    await _loadFiles();
  }

  void _pickCustom() {
    if (_state != _Rec.idle) return;
    setState(() => _profile = _custom.toProfile());
    ref.read(sharedPrefsProvider).setString(_profileKey, 'custom');
  }

  void _setCustom(CustomRecordProfile c) {
    if (_state != _Rec.idle) return;
    setState(() {
      _custom = c;
      _profile = c.toProfile();
    });
    final prefs = ref.read(sharedPrefsProvider);
    prefs.setString(_customKey, c.encode());
    prefs.setString(_profileKey, 'custom');
  }

  void _pickDevice(String? id) {
    setState(() => _deviceId = id);
    final prefs = ref.read(sharedPrefsProvider);
    if (id == null) {
      prefs.remove(_deviceKey);
    } else {
      prefs.setString(_deviceKey, id);
    }
  }

  void _pickProfile(RecordProfile pr) {
    if (_state != _Rec.idle) return;
    setState(() => _profile = pr);
    ref.read(sharedPrefsProvider).setString(_profileKey, pr.id);
  }

  void _play(FileItem f) {
    Navigator.of(context).push(fadeSlideRoute(MusicPlayerScreen(songs: _files, index: _files.indexWhere((x) => x.path == f.path).clamp(0, _files.length - 1))));
  }

  Future<void> _rename(FileItem f) async {
    final ext = f.ext;
    final dir = p.dirname(f.path);
    final c = TextEditingController(text: p.basenameWithoutExtension(f.path));
    String? error;
    final typed = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AlertDialog(
          title: const Text('Rename recording'),
          content: TextField(
            controller: c,
            autofocus: true,
            decoration: InputDecoration(suffixText: '.$ext', errorText: error),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final e = validateNewFileName(c.text, ext, (n) => File(p.join(dir, n)).existsSync(), currentName: p.basename(f.path));
                if (e != null) {
                  setSheet(() => error = e);
                } else {
                  Navigator.pop(ctx, c.text);
                }
              },
              child: const Text('Rename'),
            ),
          ],
        ),
      ),
    );
    if (typed == null) return;
    final target = p.join(dir, finalFileName(typed, ext));
    if (target == f.path) return;
    try {
      await File(f.path).rename(target);
      await ref.read(musicStatsProvider.notifier).move(f.path, target);
      try {
        await NativeBridge.instance.scanFiles([target]);
      } catch (_) {}
      if (mounted) setState(() => _note = 'Renamed to ${p.basename(target)}');
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not rename this file.\n$e');
    }
    await _loadFiles();
    ref.invalidate(storageScanProvider);
  }

  Future<void> _delete(FileItem f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this recording?'),
        content: Text(p.basename(f.path)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await File(f.path).delete();
      await ref.read(musicStatsProvider.notifier).forget(f.path);
    } catch (_) {}
    await _loadFiles();
    ref.invalidate(storageScanProvider);
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final remote = ref.watch(remoteSettingsProvider);
    final stats = ref.watch(musicStatsProvider);
    final now = DateTime.now();
    final busy = _state != _Rec.idle;
    return PopScope(
      canPop: !busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _finish();
        if (mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Voice Recorder')),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  // timer + meter
                  Center(
                    child: Text(
                      recordClock(_clock.elapsed),
                      style: TextStyle(fontSize: 56, fontWeight: FontWeight.w300, color: _state == _Rec.recording ? Colors.redAccent : scheme.onSurface, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
                  SizedBox(height: 64, child: CustomPaint(painter: _MeterPainter(_levels, scheme.primary), size: Size.infinite)),
                  const SizedBox(height: 8),
                  Text(
                    switch (_state) { _Rec.idle => 'Ready', _Rec.recording => 'Recording...', _Rec.paused => 'Paused' },
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  // controls
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (busy) IconButton(tooltip: 'Discard', iconSize: 30, icon: const Icon(Icons.delete_outline_rounded), onPressed: _discard),
                      if (busy) const SizedBox(width: 18),
                      if (!busy)
                        _BigButton(color: Colors.redAccent, icon: Icons.mic_rounded, label: 'Start recording', onTap: _start)
                      else if (_state == _Rec.recording)
                        _BigButton(color: scheme.primary, icon: Icons.pause_rounded, label: 'Pause', onTap: _pause)
                      else
                        _BigButton(color: Colors.redAccent, icon: Icons.mic_rounded, label: 'Resume', onTap: _resume),
                      if (busy) const SizedBox(width: 18),
                      if (busy) IconButton.filled(tooltip: 'Stop and save', iconSize: 30, icon: const Icon(Icons.stop_rounded), onPressed: () => _finish()),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(14)),
                      child: Row(children: [
                        Icon(Icons.error_outline_rounded, color: scheme.onErrorContainer),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_error!, style: TextStyle(color: scheme.onErrorContainer))),
                        if (_error!.contains('Settings'))
                          TextButton(onPressed: openAppSettings, child: const Text('Settings')),
                      ]),
                    ),
                  ],
                  if (_note != null) ...[
                    const SizedBox(height: 14),
                    Text(_note!, textAlign: TextAlign.center, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w600)),
                  ],
                  const SizedBox(height: 22),
                  Text('Quality', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final pr in recordProfiles)
                        if (_supported.contains(pr.format) || _supported.isEmpty)
                          ChoiceChip(
                            label: Text(pr.label),
                            selected: pr.id == _profile.id,
                            onSelected: busy ? null : (_) => _pickProfile(pr),
                          ),
                      ChoiceChip(label: const Text('Custom'), selected: _profile.id == 'custom', onSelected: busy ? null : (_) => _pickCustom()),
                    ],
                  ),
                  if (_profile.id == 'custom') _customEditor(scheme, busy),
                  const SizedBox(height: 10),
                  _micPicker(scheme, busy),
                  const SizedBox(height: 6),
                  Text('${_profile.summary}\n${_profile.hint} · ${sizePerMinute(_profile)}', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
                  if (_freeBytes != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Free space: ${formatSize(_freeBytes!)} · room for ${minutesLeftLabel(minutesLeft(_freeBytes!, _profile))} of this quality'
                      '${storageLevel(_freeBytes!) == StorageLevel.low ? ' (low: free some space soon)' : ''}',
                      style: TextStyle(color: storageLevel(_freeBytes!) == StorageLevel.ok ? scheme.onSurfaceVariant : scheme.error, fontSize: 12.5, fontWeight: storageLevel(_freeBytes!) == StorageLevel.ok ? FontWeight.w400 : FontWeight.w700),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    _serviceOn
                        ? 'Recording continues if you leave the app or switch the screen off. A notification with Pause and Stop stays visible while it records.'
                        : 'While you record, a notification with Pause and Stop is shown and the recording continues in the background. If Android does not allow that, the recording pauses when you leave the app. Android also shows its microphone indicator.',
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
                  ),
                  if (_interrupted.isNotEmpty && !busy) _interruptedCard(scheme),
                  const SizedBox(height: 22),
                  Text('Your recordings', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  if (_loadingFiles)
                    const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
                  else if (_files.isEmpty)
                    Padding(padding: const EdgeInsets.symmetric(vertical: 18), child: Text('No recordings yet.', style: TextStyle(color: scheme.onSurfaceVariant)))
                  else
                    for (final f in _files)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(backgroundColor: scheme.primaryContainer, child: Icon(Icons.graphic_eq_rounded, color: scheme.primary)),
                        title: Text(p.basenameWithoutExtension(f.path), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${dateTimeLabel(addedTimeOf(f, stats.of(f.path), now).time, now)} · ${formatSize(f.size)}'),
                        onTap: busy ? null : () => _play(f),
                        trailing: PopupMenuButton<int>(
                          tooltip: 'More',
                          enabled: !busy,
                          onSelected: (v) {
                            switch (v) {
                              case 0:
                                Navigator.of(context).push(fadeSlideRoute(AudioEditorScreen(item: f)));
                              case 1:
                                _rename(f);
                              case 2:
                                NativeBridge.instance.shareFiles([f.path]);
                              case 3:
                                _delete(f);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 0, child: Text('Edit audio (trim, fade...)')),
                            PopupMenuItem(value: 1, child: Text('Rename')),
                            PopupMenuItem(value: 2, child: Text('Share')),
                            PopupMenuItem(value: 3, child: Text('Delete')),
                          ],
                        ),
                      ),
                ],
              ),
            ),
            // banner only: never a full-screen ad while recording (blueprint 14.2)
            if (remote.musicBannerEnabled && !busy) const BottomSafe(child: BannerAdWidget()) else const BottomSafe(child: SizedBox.shrink()),
          ],
        ),
      ),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({required this.color, required this.icon, required this.label, required this.onTap});

  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color, boxShadow: [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 18, spreadRadius: 1)]),
          child: Icon(icon, color: Colors.white, size: 42),
        ),
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  _MeterPainter(this.levels, this.color);

  final List<double> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 48;
    final w = size.width / bars;
    final paint = Paint()..color = color..strokeCap = StrokeCap.round..strokeWidth = (w * 0.55).clamp(2.0, 8.0);
    final faint = Paint()..color = color.withValues(alpha: 0.18)..strokeCap = StrokeCap.round..strokeWidth = paint.strokeWidth;
    final mid = size.height / 2;
    for (var i = 0; i < bars; i++) {
      final idx = i - (bars - levels.length);
      final v = idx >= 0 ? levels[idx] : 0.0;
      final h = 3 + v * (size.height - 6);
      final x = w * i + w / 2;
      canvas.drawLine(Offset(x, mid - h / 2), Offset(x, mid + h / 2), idx >= 0 ? paint : faint);
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) => old.levels != levels || old.color != color;
}
