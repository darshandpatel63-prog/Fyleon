import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/native/native_bridge.dart';
import '../../core/utils/format.dart' show formatSize;
import 'gps_banner.dart';
import 'gps_ads.dart';
import 'gps_constants.dart';
import 'gps_models.dart';
import 'gps_prefs.dart';

enum ReviewOutcome { saved, retake, closed }

/// The photo right after the shutter (or the last photo from the thumbnail).
/// New photo: Save / Retake / Share. Already saved photo: Share / Close.
/// Closing this screen is the "safe moment" in which the camera may show its one full-screen ad (decided by the caller).
class GpsReviewScreen extends ConsumerStatefulWidget {
  const GpsReviewScreen({
    super.key,
    required this.finalPath,
    this.originalPath,
    required this.takenAt,
    this.fix,
    this.alreadySaved = false,
  });

  /// The stamped photo.
  final String finalPath;

  /// The photo exactly as the camera made it (saved too when "Also save the photo without the stamp" is on).
  final String? originalPath;
  final DateTime takenAt;

  /// Position for the hidden GPS data of the file (only used when that option is on).
  final LocationFix? fix;
  final bool alreadySaved;

  @override
  ConsumerState<GpsReviewScreen> createState() => _GpsReviewScreenState();
}

class _GpsReviewScreenState extends ConsumerState<GpsReviewScreen> {
  bool _saving = false;
  String? _error;
  int? _bytes;

  @override
  void initState() {
    super.initState();
    File(widget.finalPath).length().then((v) {
      if (mounted) setState(() => _bytes = v);
    }).catchError((_) {});
  }

  String _stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  Map<String, Object?>? _exif(GpsCamPrefs prefs) {
    final f = widget.fix;
    if (!prefs.exifGps || f == null) return null;
    return {
      'lat': f.lat,
      'lon': f.lon,
      if (f.altitude != null) 'alt': f.altitude,
      'method': f.manual ? 'MANUAL' : 'GPS',
    };
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final prefs = ref.read(gpsPrefsProvider);
      final base = 'Fyleon_GPS_${_stamp(widget.takenAt)}';
      final ms = widget.takenAt.millisecondsSinceEpoch;
      final saved = await NativeBridge.instance.saveImageToGallery(
        path: widget.finalPath,
        name: '$base.jpg',
        album: GpsConfig.albumName,
        takenMs: ms,
        exif: _exif(prefs),
      );
      if (saved == null) {
        if (mounted) setState(() => _error = 'Could not save the photo. Check that storage is not full, then try again.');
        return;
      }
      final orig = widget.originalPath;
      if (prefs.saveOriginal && orig != null) {
        // the clean photo is saved EXACTLY as the camera made it
        await NativeBridge.instance.saveImageToGallery(
          path: orig,
          name: '${base}_original.jpg',
          album: GpsConfig.albumName,
          takenMs: ms,
          exif: _exif(prefs),
        );
      }
      // small copy for the thumbnail of the camera screen
      try {
        final dir = await getApplicationSupportDirectory();
        final copy = File('${dir.path}/gps_last.jpg');
        await File(widget.finalPath).copy(copy.path);
        await ref.read(gpsPrefsProvider.notifier).update(ref.read(gpsPrefsProvider).copyWith(lastPhotoPath: copy.path));
      } catch (_) {}
      await ref.read(gpsAdTrackerProvider).onPhotoSaved();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved to Pictures / ${GpsConfig.albumName}')));
      Navigator.pop(context, ReviewOutcome.saved);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    final ok = await NativeBridge.instance.shareFiles([widget.finalPath]);
    if (!ok && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sharing is not available here.')));
  }

  @override
  Widget build(BuildContext context) {
    final saved = widget.alreadySaved;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(saved ? 'Last photo' : 'Review'),
          actions: [
            if (_bytes != null) Padding(padding: const EdgeInsets.only(right: 16), child: Center(child: Text(formatSize(_bytes!), style: const TextStyle(fontSize: 13)))),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: InteractiveViewer(
                maxScale: 6,
                child: Center(child: Image.file(File(widget.finalPath), fit: BoxFit.contain, cacheWidth: 2400, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded, color: Colors.white54, size: 64))),
              ),
            ),
            if (_error != null)
              Container(
                width: double.infinity,
                color: Colors.red.shade900,
                padding: const EdgeInsets.all(10),
                child: Text(_error!, style: const TextStyle(color: Colors.white)),
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                child: Row(
                  children: [
                    if (!saved)
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38)),
                          onPressed: _saving ? null : () => Navigator.pop(context, ReviewOutcome.retake),
                          icon: const Icon(Icons.replay_rounded),
                          label: const Text('Retake'),
                        ),
                      ),
                    if (!saved) const SizedBox(width: 8),
                    IconButton.outlined(
                      style: IconButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38)),
                      onPressed: _saving ? null : _share,
                      icon: const Icon(Icons.ios_share_rounded),
                      tooltip: 'Share (without hidden location data)',
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : (saved ? () => Navigator.pop(context, ReviewOutcome.closed) : _save),
                        icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(saved ? Icons.check_rounded : Icons.save_alt_rounded),
                        label: Text(saved ? 'Close' : (_saving ? 'Saving…' : 'Save')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const GpsBanner(),
          ],
        ),
      ),
    );
  }
}
