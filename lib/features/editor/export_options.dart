import 'package:flutter/material.dart';

import '../../core/utils/format.dart';
import 'edit_logic.dart';

/// Session 36: the choices that the audio editor and the merge screen share (format, bit rate, noise reduction, loudness).

/// Output format chips (only formats this phone can write), bit rate chips for compressed formats and the size estimate.
class FormatOptions extends StatelessWidget {
  const FormatOptions({
    super.key,
    required this.formats,
    required this.format,
    required this.bitrate,
    required this.lengthMs,
    required this.enabled,
    required this.onFormat,
    required this.onBitrate,
  });

  final List<ExportFormat> formats;
  final ExportFormat format;
  final int bitrate;
  final int lengthMs;
  final bool enabled;
  final ValueChanged<ExportFormat> onFormat;
  final ValueChanged<int> onBitrate;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rates = bitratesFor(format);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Format', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final f in formats) ChoiceChip(label: Text(f.shortLabel), selected: format == f, onSelected: enabled ? (_) => onFormat(f) : null),
          ],
        ),
        Text(format.label, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
        if (rates.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Quality', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final b in rates) ChoiceChip(label: Text(bitrateChoiceLabel(b)), selected: bitrate == b, onSelected: enabled ? (_) => onBitrate(b) : null),
            ],
          ),
        ],
        const SizedBox(height: 4),
        Text(
          'New file: ${format.shortLabel}, about ${formatSize(estimateFormatBytes(format, lengthMs, bitrate))}. The original file is never changed.'
          '${format.usesBitrate ? ' Saving re-encodes the audio, so a very small quality loss is normal.' : ''}',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
      ],
    );
  }
}

/// Spectral noise reduction strength + click removal.
class DenoiseOptions extends StatelessWidget {
  const DenoiseOptions({super.key, required this.settings, required this.enabled, required this.onChanged});

  final EnhanceSettings settings;
  final bool enabled;
  final ValueChanged<EnhanceSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Noise reduction (steady background noise: fan, hiss, hum)', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: [
            for (final d in denoiseLevels)
              ChoiceChip(label: Text(d.label), selected: settings.denoise == d.id, onSelected: enabled ? (_) => onChanged(settings.copyWith(denoise: d.id)) : null),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Remove clicks and pops'),
          subtitle: const Text('Only very short single clicks'),
          value: settings.declick,
          onChanged: enabled ? (v) => onChanged(settings.copyWith(declick: v)) : null,
        ),
      ],
    );
  }
}

/// Loudness target (LUFS): the whole result is measured first, then the volume is set so it reaches the target.
class LoudnessOptions extends StatelessWidget {
  const LoudnessOptions({super.key, required this.id, required this.enabled, required this.onChanged});

  final String id;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = loudnessChoiceById(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Make it equally loud (loudness)', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final l in loudnessChoices) ChoiceChip(label: Text(l.label), selected: id == l.id, onSelected: enabled ? (_) => onChanged(l.id) : null),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          c.lufs == null
              ? c.hint
              : '${c.hint}. Fyleon measures the whole result first (BS.1770, accurate to about 0.3 LU) and sets the volume to reach ${c.lufs!.round()} LUFS, but never louder than the loudest peak allows. Saving takes about twice as long.',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
      ],
    );
  }
}
