import 'package:flutter/material.dart';

import '../../core/capability/capability.dart';
import '../../core/native/native_bridge.dart';

/// Session 29 (Music phase M0): "Device compatibility". Shows what Fyleon knows about this phone and what each heavy
/// audio feature will do on it. Fyleon never blocks a feature because of a guess: on a slower phone it only shows a notice
/// once ("OK, Continue"). Nothing here leaves the phone.
class DeviceCompatScreen extends StatelessWidget {
  const DeviceCompatScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Device compatibility')),
      body: FutureBuilder<DeviceFacts>(
        future: NativeBridge.instance.deviceFacts(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final f = snap.data!;
          final tier = f.tier;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(Icons.phone_android_rounded, color: scheme.primary),
                        const SizedBox(width: 10),
                        Text('This phone: ${tierLabel(tier)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      ]),
                      const SizedBox(height: 10),
                      _row('Android', androidVersionName(f.sdk)),
                      _row('Memory (RAM)', ramLabel(f.ramMb)),
                      _row('Processor cores', f.cores > 0 ? '${f.cores}' : 'Unknown'),
                      _row('Android low-memory mode', f.lowRam ? 'Yes' : 'No'),
                      const SizedBox(height: 6),
                      Text(
                        tier == DeviceTier.low
                            ? 'Basic: some heavy features show a short notice first. Nothing is blocked.'
                            : 'Everything below works without a notice on this phone.',
                        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 6), child: Text('Audio features', style: Theme.of(context).textTheme.titleSmall)),
              for (final feature in AudioFeature.values)
                if (feature == AudioFeature.spatial)
                  FutureBuilder<SpatialInfo>(
                    future: NativeBridge.instance.spatialInfo(),
                    builder: (context, sp) {
                      final info = sp.data;
                      if (info == null) return _featureTile(context, feature, FeatureState.limited, detail: 'Checking...');
                      final r = spatialSummary(info);
                      return _featureTile(context, feature, r.state, detail: r.text);
                    },
                  )
                else
                  _featureTile(context, feature, featureStateFor(feature, tier)),
              const SizedBox(height: 10),
              Text(
                'Memory, cores and the Android version are read from the phone itself. If a value is unknown, Fyleon treats the phone as Standard and does not guess.',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(String a, String b) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [Expanded(child: Text(a)), Text(b, style: const TextStyle(fontWeight: FontWeight.w600))]),
      );

  Widget _featureTile(BuildContext context, AudioFeature feature, FeatureState state, {String? detail}) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (state) {
      FeatureState.full => (Icons.check_circle_rounded, Colors.green),
      FeatureState.limited => (Icons.info_rounded, Colors.orange),
      FeatureState.unsupported => (Icons.cancel_rounded, scheme.error),
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(icon, color: color),
      title: Text(featureLabel(feature)),
      subtitle: Text(detail == null ? stateLabel(state) : '${stateLabel(state)}\n$detail'),
      isThreeLine: detail != null,
    );
  }
}
