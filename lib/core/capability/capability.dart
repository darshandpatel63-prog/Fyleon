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

FeatureState featureStateFor(AudioFeature f, DeviceTier tier, {bool? spatialAvailable}) {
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
      // Fyleon has no spatial engine of its own: it only works through Android's system spatial audio, when the phone reports it
      if (spatialAvailable == null) return FeatureState.limited;
      return spatialAvailable ? FeatureState.full : FeatureState.unsupported;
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


/// Android version name for an API level ("Android 14"). Unknown levels are shown honestly as "Android (API n)".
String androidVersionName(int sdk) {
  const names = {
    28: 'Android 9',
    29: 'Android 10',
    30: 'Android 11',
    31: 'Android 12',
    32: 'Android 12L',
    33: 'Android 13',
    34: 'Android 14',
    35: 'Android 15',
    36: 'Android 16',
  };
  if (sdk <= 0) return 'Unknown';
  if (sdk < 28) return 'Android 8 or older (API $sdk)';
  return names[sdk] ?? 'Android (API $sdk)';
}

String tierLabel(DeviceTier t) => switch (t) { DeviceTier.low => 'Basic', DeviceTier.mid => 'Standard', DeviceTier.high => 'High' };

String featureLabel(AudioFeature f) => switch (f) {
      AudioFeature.equalizer => 'Equalizer',
      AudioFeature.volumeBoost => 'Volume boost',
      AudioFeature.recorderStudio => 'Studio (WAV) recording',
      AudioFeature.enhancement => 'Voice enhancement',
      AudioFeature.spatial => 'Spatial sound',
      AudioFeature.editor => 'Audio editor',
    };

String stateLabel(FeatureState s) => switch (s) {
      FeatureState.full => 'Works fully',
      FeatureState.limited => 'Works, with a notice',
      FeatureState.unsupported => 'Not available',
    };

/// "5.7 GB" / "980 MB" / "Unknown".
String ramLabel(int ramMb) {
  if (ramMb <= 0) return 'Unknown';
  if (ramMb >= 1024) return '${(ramMb / 1024).toStringAsFixed(1)} GB';
  return '$ramMb MB';
}


/// What Android reports about system spatial audio (Session 33). [supported] = Android 12L / API 32 or newer.
/// Fyleon has no spatial engine of its own and never claims Dolby: it only reports what the phone says.
class SpatialInfo {
  const SpatialInfo({this.supported = false, this.available = false, this.enabled = false, this.immersive = false});

  final bool supported;
  final bool available;
  final bool enabled;
  final bool immersive;
}

/// State + plain explanation for the Device compatibility page.
({FeatureState state, String text}) spatialSummary(SpatialInfo i) {
  if (!i.supported) return (state: FeatureState.unsupported, text: 'Needs Android 12L or newer.');
  if (!i.available) {
    return (state: FeatureState.unsupported, text: 'Not offered right now. It usually needs compatible headphones or speakers; connect them and look again.');
  }
  if (i.enabled) {
    return (state: FeatureState.full, text: 'Android spatial audio is on${i.immersive ? ' (immersive)' : ''}. Music in Fyleon uses it when the output supports it.');
  }
  return (state: FeatureState.full, text: 'Available on this phone but switched off. Turn it on in Android Settings > Sound. Fyleon cannot switch Dolby or spatial sound on by itself.');
}
