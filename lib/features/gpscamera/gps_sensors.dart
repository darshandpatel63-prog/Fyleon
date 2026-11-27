import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'gps_format.dart';

class SensorState {
  const SensorState({this.heading, this.tilt});

  /// Compass direction (0..360, MAGNETIC north) the camera looks at. null = no sensor data.
  final double? heading;

  /// Horizon tilt in degrees (-45..45). null = no sensor data.
  final double? tilt;
}

/// Compass + level from the accelerometer and magnetometer. Runs ONLY while the GPS Camera screen is open
/// ([start] / [stop]); nothing runs in the background. Smoothed so the numbers do not jump.
class GpsSensors extends Notifier<SensorState> {
  StreamSubscription<AccelerometerEvent>? _accSub;
  StreamSubscription<MagnetometerEvent>? _magSub;
  List<double>? _acc;
  List<double>? _mag;
  double? _heading;
  double? _tilt;
  bool _front = false;
  DateTime _lastPush = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  SensorState build() {
    ref.onDispose(stop);
    return const SensorState();
  }

  /// [front] = the front camera is used (the compass then points the other way round).
  void start({bool front = false}) {
    _front = front;
    if (_accSub != null) return;
    try {
      _accSub = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
        _acc = [e.x, e.y, e.z];
        _tilt = _tilt == null ? tiltDegrees(e.x, e.y) : _tilt! + 0.25 * (tiltDegrees(e.x, e.y) - _tilt!);
        _push();
      }, onError: (_) {});
      _magSub = magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) {
        _mag = [e.x, e.y, e.z];
      }, onError: (_) {});
    } catch (_) {}
  }

  void setFront(bool front) => _front = front;

  void _push() {
    final now = DateTime.now();
    if (now.difference(_lastPush).inMilliseconds < 120) return;
    _lastPush = now;
    final a = _acc;
    final m = _mag;
    if (a != null && m != null) {
      final h = headingFromSensors(a, m, front: _front);
      if (h != null) _heading = smoothAngle(_heading, h, 0.15);
    }
    state = SensorState(heading: _heading, tilt: _tilt);
  }

  void stop() {
    _accSub?.cancel();
    _magSub?.cancel();
    _accSub = null;
    _magSub = null;
  }

  /// The heading at this moment (used for the stamp when the shutter is pressed).
  double? get heading => _heading;
}

final gpsSensorsProvider = NotifierProvider<GpsSensors, SensorState>(GpsSensors.new);
