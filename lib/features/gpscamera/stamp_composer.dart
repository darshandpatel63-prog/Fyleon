import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import 'gps_format.dart';
import 'gps_models.dart';
import 'stamp_renderer.dart';

class ComposeResult {
  const ComposeResult({required this.path, required this.width, required this.height, required this.reencoded});

  /// The finished JPEG (in the temporary folder; the gallery copy is made by the native saver).
  final String path;
  final int width;
  final int height;

  /// false = the camera file was used as it is (no stamp, no crop, no resize): no quality loss at all.
  final bool reencoded;
}

/// Puts the stamp on the camera photo and writes ONE JPEG:
///  - the camera JPEG is decoded once (full resolution), turned upright, cropped to the chosen picture shape,
///    the stamp is drawn on it, and the result is encoded once (quality 95 / 92 / 88 by the quality setting);
///  - when nothing has to change (no stamp, no crop, no resize) the camera file is used UNCHANGED (no second compression).
/// Returns null when it fails (out of memory...). The caller then offers to save the photo without the stamp.
Future<ComposeResult?> composePhoto({
  required String sourcePath,
  required CaptureQuality quality,
  required double? cropLongOverShort,
  required bool drawStamp,
  required StampContent content,
  required StampSettings settings,
  required Directory outDir,
  ui.Image? map,
  ui.Image? logo,
}) async {
  try {
    final src = File(sourcePath);
    final bytes = await src.readAsBytes();
    final info = parseJpegInfo(bytes);
    final stamp = drawStamp ? StampPainter(content: content, settings: settings, map: map, logo: logo) : null;
    final hasStamp = stamp != null && !stamp.isEmpty;

    // can the camera file be used as it is?
    final sw = info.width;
    final sh = info.height;
    if (!hasStamp && sw != null && sh != null) {
      final swap = orientationSwaps(info.orientation ?? 1);
      final uw = swap ? sh : sw;
      final uh = swap ? sw : sh;
      final crop = centerCrop(uw, uh, cropLongOverShort);
      final maxEdge = quality.maxLongEdge;
      final longEdge = uw > uh ? uw : uh;
      final needsCrop = crop.w != uw || crop.h != uh;
      final needsResize = maxEdge != null && longEdge > maxEdge;
      if (!needsCrop && !needsResize) {
        final out = File('${outDir.path}/gps_final_${DateTime.now().microsecondsSinceEpoch}.jpg');
        await out.writeAsBytes(bytes, flush: true);
        return ComposeResult(path: out.path, width: uw, height: uh, reencoded: false);
      }
    }

    // decode once
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    final photo = frame.image;
    try {
      final o = manualOrientation(info, photo.width, photo.height);
      final storedW = photo.width;
      final storedH = photo.height;
      final swap = orientationSwaps(o);
      final uw = swap ? storedH : storedW;
      final uh = swap ? storedW : storedH;
      final crop = centerCrop(uw, uh, cropLongOverShort);

      // output size (only ever smaller than the camera, never enlarged)
      var scale = 1.0;
      final maxEdge = quality.maxLongEdge;
      final longEdge = crop.w > crop.h ? crop.w : crop.h;
      if (maxEdge != null && longEdge > maxEdge) scale = maxEdge / longEdge;
      final ow = (crop.w * scale).round().clamp(1, 20000);
      final oh = (crop.h * scale).round().clamp(1, 20000);

      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      canvas.save();
      canvas.scale(ow / crop.w, oh / crop.h);
      canvas.translate(-crop.x.toDouble(), -crop.y.toDouble());
      if (o > 1) canvas.transform(Float64List.fromList(orientationMatrix(o, storedW, storedH)));
      canvas.drawImage(photo, ui.Offset.zero, ui.Paint()..filterQuality = ui.FilterQuality.high);
      canvas.restore();

      if (hasStamp) {
        final r = stampRect(photo: ui.Size(ow.toDouble(), oh.toDouble()), designSize: stamp.designSize, s: settings);
        stamp.paint(canvas, r);
      }

      final pic = rec.endRecording();
      final out = await pic.toImage(ow, oh);
      pic.dispose();
      final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
      out.dispose();
      if (data == null) return null;
      final rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final jpeg = await _encodeJpeg(rgba, ow, oh, quality.jpegQuality);
      final file = File('${outDir.path}/gps_final_${DateTime.now().microsecondsSinceEpoch}.jpg');
      await file.writeAsBytes(jpeg, flush: true);
      return ComposeResult(path: file.path, width: ow, height: oh, reencoded: true);
    } finally {
      photo.dispose();
    }
  } catch (_) {
    return null;
  }
}

/// JPEG encoding runs in another isolate, so the screen stays smooth. The pixels are moved, not copied.
Future<Uint8List> _encodeJpeg(Uint8List rgba, int w, int h, int quality) {
  final t = TransferableTypedData.fromList([rgba]);
  return Isolate.run(() {
    final image = img.Image.fromBytes(width: w, height: h, bytes: t.materialize(), numChannels: 4);
    return img.encodeJpg(image, quality: quality);
  });
}
