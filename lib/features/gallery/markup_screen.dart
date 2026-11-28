import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import '../../core/native/native_bridge.dart';
import '../../shared/widgets/bottom_safe.dart';
import '../files/data/file_ops.dart';
import 'edit_history.dart';
import 'gallery_tools.dart';

// ---------------------------------------------------------------- model + painting (shared by preview and export)

enum MarkTool { pen, highlighter, arrow, rect, ellipse, text, redact }

extension MarkToolX on MarkTool {
  String get label => switch (this) {
        MarkTool.pen => 'Pen',
        MarkTool.highlighter => 'Highlight',
        MarkTool.arrow => 'Arrow',
        MarkTool.rect => 'Box',
        MarkTool.ellipse => 'Circle',
        MarkTool.text => 'Text',
        MarkTool.redact => 'Redact',
      };

  IconData get icon => switch (this) {
        MarkTool.pen => Icons.edit_rounded,
        MarkTool.highlighter => Icons.border_color_rounded,
        MarkTool.arrow => Icons.north_east_rounded,
        MarkTool.rect => Icons.crop_square_rounded,
        MarkTool.ellipse => Icons.circle_outlined,
        MarkTool.text => Icons.title_rounded,
        MarkTool.redact => Icons.check_box_outline_blank_rounded,
      };
}

/// One drawn item. Points are fractions (0..1) of the picture, [width] is a fraction of the picture width,
/// so the same shape looks the same on the screen and in the full-size picture.
class MarkShape {
  const MarkShape({required this.tool, required this.color, required this.width, required this.pts, this.text = ''});

  final MarkTool tool;
  final Color color;
  final double width;
  final List<Offset> pts;
  final String text;

  MarkShape withPoints(List<Offset> next) => MarkShape(tool: tool, color: color, width: width, pts: next, text: text);
}

/// The two wings of an arrow head at [tip], for a line coming from [from]. Pure, unit tested.
(Offset, Offset) arrowWings(Offset from, Offset tip, double length) {
  final angle = math.atan2(tip.dy - from.dy, tip.dx - from.dx);
  const spread = 0.5; // about 29 degrees
  return (
    Offset(tip.dx - length * math.cos(angle - spread), tip.dy - length * math.sin(angle - spread)),
    Offset(tip.dx - length * math.cos(angle + spread), tip.dy - length * math.sin(angle + spread)),
  );
}

void paintShapes(Canvas canvas, Size size, List<MarkShape> shapes) {
  for (final s in shapes) {
    if (s.pts.isEmpty) continue;
    final w = math.max(1.0, s.width * size.width);
    Offset pt(int i) => Offset(s.pts[i].dx * size.width, s.pts[i].dy * size.height);
    final stroke = Paint()
      ..color = s.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    switch (s.tool) {
      case MarkTool.pen:
      case MarkTool.highlighter:
        final paint = s.tool == MarkTool.highlighter
            ? (stroke
              ..color = s.color.withValues(alpha: 0.4)
              ..strokeWidth = w * 3
              ..strokeCap = StrokeCap.square)
            : stroke;
        if (s.pts.length == 1) {
          canvas.drawCircle(pt(0), paint.strokeWidth / 2, Paint()..color = paint.color);
        } else {
          final path = Path()..moveTo(pt(0).dx, pt(0).dy);
          for (var i = 1; i < s.pts.length; i++) {
            path.lineTo(pt(i).dx, pt(i).dy);
          }
          canvas.drawPath(path, paint);
        }
      case MarkTool.arrow:
        if (s.pts.length < 2) break;
        final a = pt(0);
        final b = pt(1);
        canvas.drawLine(a, b, stroke);
        if ((b - a).distance > w) {
          final wings = arrowWings(a, b, w * 4.5);
          canvas.drawLine(b, wings.$1, stroke);
          canvas.drawLine(b, wings.$2, stroke);
        }
      case MarkTool.rect:
        if (s.pts.length >= 2) canvas.drawRect(Rect.fromPoints(pt(0), pt(1)), stroke);
      case MarkTool.ellipse:
        if (s.pts.length >= 2) canvas.drawOval(Rect.fromPoints(pt(0), pt(1)), stroke);
      case MarkTool.redact:
        // solid and fully opaque: nothing of the picture below can be recovered from the saved file
        if (s.pts.length >= 2) canvas.drawRect(Rect.fromPoints(pt(0), pt(1)), Paint()..color = const Color(0xFF000000));
      case MarkTool.text:
        final tp = TextPainter(
          text: TextSpan(
            text: s.text,
            style: TextStyle(color: s.color, fontSize: w * 4, fontWeight: FontWeight.w700, shadows: const [Shadow(blurRadius: 3, color: Colors.black54)]),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: size.width * 0.9);
        tp.paint(canvas, pt(0));
    }
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.image, this.shapes);

  final ui.Image image;
  final List<MarkShape> shapes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    paintShapes(canvas, size, shapes);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.shapes != shapes || old.image != image;
}

class _RgbaJob {
  const _RgbaJob(this.w, this.h, this.rgba, this.png, this.quality);

  final int w;
  final int h;
  final Uint8List rgba;
  final bool png;
  final int quality;
}

Uint8List _encodeRgba(_RgbaJob j) {
  final im = img.Image.fromBytes(width: j.w, height: j.h, bytes: j.rgba.buffer, numChannels: 4);
  return Uint8List.fromList(j.png ? img.encodePng(im) : img.encodeJpg(im, quality: j.quality));
}

// ---------------------------------------------------------------- screen

const _palette = <Color>[
  Color(0xFFEF4444),
  Color(0xFFF59E0B),
  Color(0xFFFACC15),
  Color(0xFF22C55E),
  Color(0xFF3B82F6),
  Color(0xFFA855F7),
  Color(0xFFFFFFFF),
  Color(0xFF111111),
];

/// Draw on a picture: pen, highlighter, arrow, box, circle, text and a solid-black redact box.
/// Saves a copy (or replaces the original). Pops with `true` when saved.
class MarkupScreen extends StatefulWidget {
  const MarkupScreen({super.key, required this.path});

  final String path;

  @override
  State<MarkupScreen> createState() => _MarkupScreenState();
}

class _MarkupScreenState extends State<MarkupScreen> {
  final _h = EditHistory<List<MarkShape>>(const []);
  ui.Image? _image;
  bool _failed = false;
  bool _saving = false;
  MarkTool _tool = MarkTool.pen;
  Color _color = _palette.first;
  double _width = 0.008;

  List<MarkShape> get _shapes => _h.current;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final bytes = await File(widget.path).readAsBytes();
      var codec = await ui.instantiateImageCodec(bytes);
      var frame = await codec.getNextFrame();
      var image = frame.image;
      const maxSide = 4096;
      if (image.width > maxSide || image.height > maxSide) {
        final wide = image.width >= image.height;
        image.dispose();
        codec = await ui.instantiateImageCodec(bytes, targetWidth: wide ? maxSide : null, targetHeight: wide ? null : maxSide);
        frame = await codec.getNextFrame();
        image = frame.image;
      }
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() => _image = image);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Offset _norm(Offset local, Size box) => Offset((local.dx / box.width).clamp(0.0, 1.0), (local.dy / box.height).clamp(0.0, 1.0));

  void _start(Offset local, Size box) {
    if (_tool == MarkTool.text) return;
    final pt = _norm(local, box);
    _h.checkpoint();
    final shape = MarkShape(tool: _tool, color: _color, width: _width, pts: [pt]);
    setState(() => _h.update([..._shapes, shape]));
  }

  void _move(Offset local, Size box) {
    if (_tool == MarkTool.text || _shapes.isEmpty) return;
    final pt = _norm(local, box);
    final last = _shapes.last;
    final next = (_tool == MarkTool.pen || _tool == MarkTool.highlighter) ? [...last.pts, pt] : [last.pts.first, pt];
    setState(() => _h.update([..._shapes.sublist(0, _shapes.length - 1), last.withPoints(next)]));
  }

  Future<void> _addText(Offset local, Size box) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Text'),
        content: TextField(controller: controller, autofocus: true, maxLines: 3, minLines: 1, textCapitalization: TextCapitalization.sentences),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Add')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    setState(() => _h.commit([..._shapes, MarkShape(tool: MarkTool.text, color: _color, width: _width, pts: [_norm(local, box)], text: text.trim())]));
  }

  Future<bool> _confirmDiscard() async {
    if (_shapes.isEmpty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard your drawing?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep drawing')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Discard')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _save() async {
    final image = _image;
    if (image == null || _shapes.isEmpty) {
      Navigator.of(context).pop(false);
      return;
    }
    final ext = p.extension(widget.path).toLowerCase();
    final png = ext == '.png';
    final canReplace = ext == '.jpg' || ext == '.jpeg' || png;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('Save as a copy'), subtitle: const Text('Keeps the original picture'), onTap: () => Navigator.pop(ctx, 'copy')),
            if (canReplace)
              ListTile(
                leading: const Icon(Icons.save_rounded),
                title: const Text('Replace the original'),
                subtitle: const Text('The old picture is overwritten (redacted parts are gone for good)'),
                onTap: () => Navigator.pop(ctx, 'replace'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final w = image.width;
      final h = image.height;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      canvas.drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.high);
      paintShapes(canvas, Size(w.toDouble(), h.toDouble()), _shapes);
      final picture = rec.endRecording();
      final out = await picture.toImage(w, h);
      final data = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
      out.dispose();
      picture.dispose();
      if (data == null) throw const FileOpException('The picture could not be drawn.');
      final bytes = await compute(_encodeRgba, _RgbaJob(w, h, data.buffer.asUint8List(), png, 93));
      final String target;
      if (choice == 'replace') {
        target = widget.path;
      } else {
        target = uniquePath(p.dirname(widget.path), '${p.basenameWithoutExtension(widget.path)}_marked${png ? '.png' : '.jpg'}');
      }
      await File(target).writeAsBytes(bytes, flush: true);
      await NativeBridge.instance.scanFiles([target]);
      galleryDirty.value++;
      messenger.showSnackBar(SnackBar(content: Text('Saved: ${p.basename(target)}')));
      navigator.pop(true);
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e).message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final image = _image;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _confirmDiscard()) nav.pop(false);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await _confirmDiscard()) nav.pop(false);
            },
          ),
          title: const Text('Markup'),
          actions: [
            IconButton(tooltip: 'Undo', icon: const Icon(Icons.undo_rounded), onPressed: _h.canUndo ? () => setState(_h.undo) : null),
            IconButton(tooltip: 'Redo', icon: const Icon(Icons.redo_rounded), onPressed: _h.canRedo ? () => setState(_h.redo) : null),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                onPressed: (image == null || _saving || _shapes.isEmpty) ? null : _save,
                child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save'),
              ),
            ),
          ],
        ),
        body: _failed
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('This picture cannot be opened for drawing.', style: TextStyle(color: Colors.white70), textAlign: TextAlign.center)))
            : Column(
                children: [
                  Expanded(
                    child: image == null
                        ? const Center(child: CircularProgressIndicator())
                        : LayoutBuilder(
                            builder: (context, c) {
                              final scale = math.min(c.maxWidth / image.width, c.maxHeight / image.height);
                              final box = Size(image.width * scale, image.height * scale);
                              return Center(
                                child: GestureDetector(
                                  onPanStart: (d) => _start(d.localPosition, box),
                                  onPanUpdate: (d) => _move(d.localPosition, box),
                                  onTapUp: (d) {
                                    if (_tool == MarkTool.text) {
                                      _addText(d.localPosition, box);
                                    } else {
                                      // a single tap draws a dot (pen / highlighter) or nothing for shapes
                                      if (_tool == MarkTool.pen || _tool == MarkTool.highlighter) {
                                        _start(d.localPosition, box);
                                      }
                                    }
                                  },
                                  child: SizedBox(width: box.width, height: box.height, child: CustomPaint(painter: _MarkPainter(image, _shapes))),
                                ),
                              );
                            },
                          ),
                  ),
                  BottomSafe(
                    child: Container(
                      color: scheme.surfaceContainerHigh,
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 62,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: [
                                for (final t in MarkTool.values)
                                  InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => setState(() => _tool = t),
                                    child: Container(
                                      width: 68,
                                      margin: const EdgeInsets.only(right: 6),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(14),
                                        color: _tool == t ? scheme.primaryContainer : Colors.transparent,
                                      ),
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(t.icon, color: _tool == t ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
                                          const SizedBox(height: 2),
                                          Text(t.label, style: TextStyle(fontSize: 11.5, fontWeight: _tool == t ? FontWeight.w800 : FontWeight.w500)),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (_tool != MarkTool.redact)
                            SizedBox(
                              height: 40,
                              child: ListView(
                                scrollDirection: Axis.horizontal,
                                children: [
                                  for (final col in _palette)
                                    GestureDetector(
                                      onTap: () => setState(() => _color = col),
                                      child: Container(
                                        width: 30,
                                        height: 30,
                                        margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
                                        decoration: BoxDecoration(
                                          color: col,
                                          shape: BoxShape.circle,
                                          border: Border.all(color: _color == col ? scheme.primary : Colors.white30, width: _color == col ? 3 : 1),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text('Redact draws a solid black box. Blur can be undone by tools, a black box cannot.', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                            ),
                          if (_tool != MarkTool.redact)
                            Row(
                              children: [
                                const SizedBox(width: 8),
                                Text(_tool == MarkTool.text ? 'Size' : 'Thickness', style: const TextStyle(fontSize: 12.5)),
                                Expanded(child: Slider(value: _width, min: 0.003, max: 0.03, onChanged: (v) => setState(() => _width = v))),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
