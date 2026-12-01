/// Session 26 (Music phase M0): the shared capability / low-performance contract (blueprint 6.5).
/// Pure Dart (unit tested). The native side only reports facts; this file decides what they mean.

enum DeviceTier { low, mid, high }

/// Facts about this phone (never guessed: unknown = 0 / false and the tier then stays "mid").
class DeviceFacts {
  const DeviceFacts({this.ramMb = 0, this.lowRam = false, this.sdk = 0, this.cores = 0});

  final int ramMb;
  final bool lowRam;
  final int sdk;
  final int cores;

  static DeviceFacts fromMap(Map<Object?, Object?> m) {
    int n(Object? v) => v is num && v > 0 ? v.toInt() : 0;
    return DeviceFacts(ramMb: n(m['ramMb']), lowRam: m['lowRam'] == true, sdk: n(m['sdk']), cores: n(m['cores']));
  }

  /// low: Android "low RAM" flag, or under 3 GB RAM, or fewer than 4 cores, or Android 9 and older.
  /// high: 6 GB+ RAM and 8+ cores. Everything else (and anything unknown) = mid.
  DeviceTier get tier {
    if (lowRam) return DeviceTier.low;
    if (ramMb > 0 && ramMb < 3000) return DeviceTier.low;
    if (cores > 0 && cores < 4) return DeviceTier.low;
    if (sdk > 0 && sdk < 28) return DeviceTier.low;
    if (ramMb >= 6000 && cores >= 8) return DeviceTier.high;
    return DeviceTier.mid;
  }
}

enum FeatureState { full, limited, unsupported }

/// Heavy audio features (blueprint 6.5). Light ones (equalizer, recorder) are never blocked, only warned on a low phone.
enum AudioFeature { equalizer, volumeBoost, recorderStudio, enhancement, spatial, editor }

FeatureState featureStateFor(AudioFeature f, DeviceTier tier) {
  switch (f) {
    case AudioFeature.equalizer:
    case AudioFeature.volumeBoost:
      return FeatureState.full; // the phone's own effect, light
    case AudioFeature.recorderStudio:
    case AudioFeature.editor:
      return tier == DeviceTier.low ? FeatureState.limited : FeatureState.full;
    case AudioFeature.enhancement:
      return switch (tier) { DeviceTier.low => FeatureState.limited, _ => FeatureState.full };
    case AudioFeature.spatial:
      return FeatureState.limited; // needs a detected system path; decided by the spatial phase
  }
}

/// Text of the one-time "OK, Continue" dialog for a limited feature (null = no dialog needed).
String? lowPerformanceMessage(AudioFeature f, DeviceTier tier) {
  if (tier != DeviceTier.low) return null;
  return switch (f) {
    AudioFeature.equalizer => 'This phone has little memory. The equalizer is light, but it can use a little more battery. You can switch it off at any time.',
    AudioFeature.volumeBoost => 'A volume boost can sound distorted on some phones and speakers. Keep it low and switch it off if the sound crackles.',
    AudioFeature.recorderStudio => 'Studio (WAV) makes very large files and needs more storage. Voice note or Standard is better on this phone.',
    AudioFeature.enhancement => 'Voice enhancement is heavy work for this phone. It may be slow and warm the phone. Try a short file first.',
    AudioFeature.editor => 'Saving re-encodes the audio and can take a while on this phone. Keep the app open until it is finished.',
    AudioFeature.spatial => null,
  };
}
