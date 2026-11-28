import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/utils/format.dart';
import '../files/domain/file_item.dart';
import '../gpscamera/gps_format.dart' show formatDecimalCoord;
import 'exif_reader.dart';

/// Bottom sheet with the facts of one picture (file facts + EXIF when the file has it).
Future<void> showPhotoInfo(BuildContext context, FileItem item) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _PhotoInfoSheet(item: item),
  );
}

class _PhotoInfoSheet extends StatelessWidget {
  const _PhotoInfoSheet({required this.item});

  final FileItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
        child: FutureBuilder<ExifData>(
          future: readExifFile(item.path),
          builder: (context, snap) {
            final x = snap.data;
            final rows = <(IconData, String, String)>[
              (Icons.image_outlined, 'File', item.name),
              (Icons.folder_outlined, 'Folder', item.path.substring(0, item.path.length - item.name.length)),
              (Icons.sd_storage_outlined, 'Size', formatSize(item.size)),
              if (x?.width != null && x?.height != null) (Icons.aspect_ratio_rounded, 'Picture size', '${x!.width} x ${x.height}  (${(x.width! * x.height! / 1000000).toStringAsFixed(1)} MP)'),
              (Icons.edit_calendar_outlined, 'File date', formatDate(item.modified)),
              if (x?.taken != null) (Icons.photo_camera_outlined, 'Taken', _dateTime(x!.taken!)),
              if (x?.camera != null) (Icons.camera_alt_outlined, 'Camera', x!.camera!),
              if (x?.lens != null) (Icons.lens_outlined, 'Lens', x!.lens!),
              if (x != null && (x.exposureText != null || x.apertureText != null || x.iso != null || x.focalText != null))
                (
                  Icons.tune_rounded,
                  'Settings',
                  [
                    if (x.apertureText != null) x.apertureText!,
                    if (x.exposureText != null) x.exposureText!,
                    if (x.iso != null) 'ISO ${x.iso}',
                    if (x.focalText != null) x.focalText!,
                  ].join('   '),
                ),
              if (x?.software != null) (Icons.memory_rounded, 'Software', x!.software!),
              if (x != null && x.hasGps)
                (
                  Icons.place_outlined,
                  'Location',
                  '${formatDecimalCoord(x.lat!, isLat: true)}, ${formatDecimalCoord(x.lon!, isLat: false)}${x.altitude != null ? '   ${x.altitude!.round()} m' : ''}',
                ),
            ];
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              children: [
                Text('Details', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                for (final r in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(r.$1, size: 20, color: scheme.primary),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.$2, style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
                              SelectableText(r.$3, style: const TextStyle(fontSize: 14.5)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (snap.connectionState != ConnectionState.done) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
                if (snap.connectionState == ConnectionState.done && (x == null || x.isEmpty))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('No camera data in this file.', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                  ),
                if (x != null && x.hasGps) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: scheme.tertiaryContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      children: [
                        Icon(Icons.shield_outlined, color: scheme.onTertiaryContainer),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'This picture contains its location. Use "Share without location" to send a clean copy.',
                            style: TextStyle(fontSize: 12.5, color: scheme.onTertiaryContainer),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy coordinates'),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: '${x.lat!.toStringAsFixed(6)}, ${x.lon!.toStringAsFixed(6)}'));
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Coordinates copied')));
                      },
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

String _dateTime(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${formatDate(t)}  ${two(t.hour)}:${two(t.minute)}';
}
