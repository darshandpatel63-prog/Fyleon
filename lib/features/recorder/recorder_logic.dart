/// Pure Voice Recorder logic (Session 25, unit tested).

/// A recording profile (blueprint 12.1). v1 offers a short list; custom profiles come in the recorder phase.
class RecordProfile {
  const RecordProfile({
    required this.id,
    required this.label,
    required this.hint,
    required this.format,
    required this.sampleRate,
    required this.channels,
    required this.bitRate,
  });

  final String id;
  final String label;
  final String hint;

  /// 'aac' (.m4a) or 'wav' (.wav, uncompressed 16-bit)
  final String format;
  final int sampleRate;
  final int channels;

  /// bits per second for compressed formats, 0 for WAV
  final int bitRate;

  String get extension => format == 'wav' ? 'wav' : 'm4a';

  /// What the file will be, in plain words (the label always matches what is really recorded).
  String get summary {
    final ch = channels == 1 ? 'mono' : 'stereo';
    var khz = (sampleRate / 1000).toStringAsFixed(2); // 44100 -> 44.10, 22050 -> 22.05, 48000 -> 48.00
    if (khz.endsWith('.00')) {
      khz = khz.substring(0, khz.length - 3);
    } else if (khz.endsWith('0')) {
      khz = khz.substring(0, khz.length - 1);
    }
    return format == 'wav' ? 'WAV 16-bit · $khz kHz · $ch' : 'AAC · ${bitRate ~/ 1000} kbps · $khz kHz · $ch';
  }

  /// Rough size of one minute (for the storage hint).
  int get bytesPerMinute => format == 'wav' ? sampleRate * channels * 2 * 60 : bitRate ~/ 8 * 60;
}

const recordProfiles = <RecordProfile>[
  RecordProfile(id: 'voice', label: 'Voice note', hint: 'Small files, clear speech', format: 'aac', sampleRate: 22050, channels: 1, bitRate: 48000),
  RecordProfile(id: 'standard', label: 'Standard', hint: 'Good for lectures and meetings', format: 'aac', sampleRate: 44100, channels: 1, bitRate: 96000),
  RecordProfile(id: 'high', label: 'High quality', hint: 'Music, interviews', format: 'aac', sampleRate: 44100, channels: 2, bitRate: 192000),
  RecordProfile(id: 'studio', label: 'Studio (WAV)', hint: 'Uncompressed, big files', format: 'wav', sampleRate: 48000, channels: 2, bitRate: 0),
];

RecordProfile profileById(String? id) => recordProfiles.firstWhere((p) => p.id == id, orElse: () => recordProfiles[1]);

String _two(int v) => v.toString().padLeft(2, '0');

/// "Recording 2026-11-29 10-13-05.m4a" (no characters that file systems dislike).
String recordingFileName(DateTime t, String extension) =>
    'Recording ${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}-${_two(t.minute)}-${_two(t.second)}.$extension';

/// Hidden working name while recording; renamed to the real name when the recording is stopped.
String workingFileName(DateTime t, String extension) => '.recording_${t.millisecondsSinceEpoch}.$extension';

/// dBFS (about -60..0, record package) -> 0..1 for the level meter.
double levelFromDb(double db) {
  if (db.isNaN) return 0;
  if (db <= -60) return 0;
  if (db >= 0) return 1;
  return (db + 60) / 60;
}

/// "0:07", "12:03", "1:02:09" with tenths hidden.
String recordClock(Duration d) {
  final h = d.inHours;
  final m = _two(d.inMinutes.remainder(60));
  final s = _two(d.inSeconds.remainder(60));
  return h > 0 ? '$h:$m:$s' : '${d.inMinutes}:$s';
}

/// A readable size estimate: "about 0.7 MB per minute".
String sizePerMinute(RecordProfile p) {
  final mb = p.bytesPerMinute / (1024 * 1024);
  return mb < 10 ? 'about ${mb.toStringAsFixed(1)} MB per minute' : 'about ${mb.round()} MB per minute';
}

/// Keeps only the last [max] values (the meter shows a short history).
List<double> pushLevel(List<double> old, double v, {int max = 48}) {
  final next = [...old, v];
  return next.length > max ? next.sublist(next.length - max) : next;
}


/// Session 30 (M5b): recovery of interrupted recordings.
/// While recording, the file has a hidden working name; when it is still there later, the recording was interrupted
/// (app swiped away, phone restarted, battery died).
final _workingName = RegExp(r'^\.recording_(\d+)\.(m4a|wav)$');

bool isWorkingFileName(String name) => _workingName.hasMatch(name);

/// The moment the interrupted recording was started (it is part of the working name), or null.
DateTime? workingStartTime(String name) {
  final m = _workingName.firstMatch(name);
  if (m == null) return null;
  final ms = int.tryParse(m.group(1)!);
  return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
}

String workingExtension(String name) => _workingName.firstMatch(name)?.group(2) ?? 'm4a';

/// "Recovered recording 2026-11-29 10-13-05.m4a"
String recoveredFileName(DateTime started, String extension) => 'Recovered ${recordingFileName(started, extension).replaceFirst('Recording', 'recording')}';

// ---------------------------------------------------------------------------------------------------------------------
// Session 31: free-space guard

enum StorageLevel { ok, low, critical }

const criticalFreeBytes = 50 * 1024 * 1024;
const lowFreeBytes = 300 * 1024 * 1024;

/// critical: under 50 MB (recording must stop), low: under 300 MB (warn), otherwise ok.
StorageLevel storageLevel(int freeBytes) => freeBytes < criticalFreeBytes ? StorageLevel.critical : (freeBytes < lowFreeBytes ? StorageLevel.low : StorageLevel.ok);

/// How many whole minutes can still be recorded with [profile] before the free space gets critical (never negative).
int minutesLeft(int freeBytes, RecordProfile profile) {
  final usable = freeBytes - criticalFreeBytes;
  if (usable <= 0 || profile.bytesPerMinute <= 0) return 0;
  return usable ~/ profile.bytesPerMinute;
}

/// "less than 1 min" / "about 45 min" / "about 2 h 10 min" / "more than 24 h"
String minutesLeftLabel(int minutes) {
  if (minutes < 1) return 'less than 1 min';
  if (minutes >= 24 * 60) return 'more than 24 h';
  if (minutes < 60) return 'about $minutes min';
  final h = minutes ~/ 60, m = minutes % 60;
  return m == 0 ? 'about $h h' : 'about $h h $m min';
}

// ---------------------------------------------------------------------------------------------------------------------
// Session 32: renaming a recording

/// The file name for what the owner typed: a typed ".m4a" / ".wav" is not doubled ("Lecture" and "Lecture.m4a" both give "Lecture.m4a").
String finalFileName(String raw, String ext) {
  var base = raw.trim();
  if (base.toLowerCase().endsWith('.${ext.toLowerCase()}')) base = base.substring(0, base.length - ext.length - 1).trim();
  return '$base.$ext';
}

/// A message for the owner when the new name cannot be used, null when it is fine. [currentName] (the file's present name) is allowed.
String? validateNewFileName(String raw, String ext, bool Function(String candidate) exists, {String? currentName}) {
  final name = finalFileName(raw, ext);
  final base = name.substring(0, name.length - ext.length - 1);
  if (base.isEmpty) return 'Write a name.';
  if (RegExp(r'[\\/:*?"<>|\u0000-\u001f]').hasMatch(base)) return 'The name cannot contain / \\ : * ? " < > |';
  if (base.startsWith('.')) return 'The name cannot start with a dot.';
  if (base.length > 100) return 'The name can have at most 100 letters.';
  if (name != currentName && exists(name)) return 'A file with this name already exists.';
  return null;
}

// ---------------------------------------------------------------------------------------------------------------------
// Session 35: the owner's own recording quality

/// "Custom" quality: the owner chooses format, sample rate, mono / stereo and (for AAC) the bit rate.
class CustomRecordProfile {
  const CustomRecordProfile({this.format = 'aac', this.sampleRate = 44100, this.channels = 1, this.bitRate = 128000});

  final String format;
  final int sampleRate;
  final int channels;
  final int bitRate;

  static const sampleRates = <int>[16000, 22050, 44100, 48000];
  static const bitRates = <int>[32000, 64000, 96000, 128000, 192000, 256000, 320000];

  CustomRecordProfile copyWith({String? format, int? sampleRate, int? channels, int? bitRate}) => CustomRecordProfile(
        format: format ?? this.format,
        sampleRate: sampleRate ?? this.sampleRate,
        channels: channels ?? this.channels,
        bitRate: bitRate ?? this.bitRate,
      );

  /// A message when the combination makes no sense, null when it is fine.
  String? validate() {
    if (format != 'aac' && format != 'wav') return 'Choose AAC (small) or WAV (uncompressed).';
    if (!sampleRates.contains(sampleRate)) return 'Choose one of the listed sample rates.';
    if (channels != 1 && channels != 2) return 'Choose mono or stereo.';
    if (format == 'aac' && !bitRates.contains(bitRate)) return 'Choose one of the listed bit rates.';
    return null;
  }

  /// A hint (not an error) when the choice wastes space or sounds poor, null when it is sensible.
  String? advice() {
    if (format == 'wav') return sampleRate >= 44100 && channels == 2 ? 'WAV stereo is very large: ${sizePerMinute(toProfile())}.' : null;
    final perChannel = bitRate / channels;
    if (perChannel < 48000 && sampleRate >= 44100) return 'A low bit rate with a high sample rate sounds muffled. Try a higher bit rate or a lower sample rate.';
    if (perChannel > 160000 && sampleRate <= 22050) return 'A high bit rate does not help at a low sample rate. Lower the bit rate to save space.';
    return null;
  }

  RecordProfile toProfile() => RecordProfile(
        id: 'custom',
        label: 'Custom',
        hint: 'Your own settings',
        format: format,
        sampleRate: sampleRate,
        channels: channels,
        bitRate: format == 'wav' ? 0 : bitRate,
      );

  String encode() => '$format|$sampleRate|$channels|$bitRate';

  static CustomRecordProfile decode(String? raw) {
    if (raw == null) return const CustomRecordProfile();
    final p = raw.split('|');
    if (p.length != 4) return const CustomRecordProfile();
    final r = CustomRecordProfile(format: p[0], sampleRate: int.tryParse(p[1]) ?? 44100, channels: int.tryParse(p[2]) ?? 1, bitRate: int.tryParse(p[3]) ?? 128000);
    return r.validate() == null ? r : const CustomRecordProfile();
  }
}
