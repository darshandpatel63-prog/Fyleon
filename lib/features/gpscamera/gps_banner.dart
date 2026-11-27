import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../core/remote/remote_settings.dart';
import '../ads/ad_service.dart';

/// The ONE banner of the GPS Camera: a fixed strip at the very bottom of the camera and review screens.
/// It sits OUTSIDE the camera picture, so it can never appear in a photo (photos come from the camera, not from a
/// screen capture). Shows nothing (and takes no space) until an ad is loaded, and is switched off by `ads.gpsBanner`.
class GpsBanner extends ConsumerStatefulWidget {
  const GpsBanner({super.key});

  @override
  ConsumerState<GpsBanner> createState() => _GpsBannerState();
}

class _GpsBannerState extends ConsumerState<GpsBanner> {
  BannerAd? _ad;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final ads = ref.read(adServiceProvider);
    if (!ads.supported) return;
    await ads.init();
    if (!mounted || !ads.initialized || !ads.bannerAllowed) return;
    if (!ref.read(remoteSettingsProvider).gpsBannerEnabled) return;
    final ad = BannerAd(
      adUnitId: ads.ids.banner,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (mounted) setState(() => _ad = null);
        },
      ),
    );
    _ad = ad;
    await ad.load();
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(remoteSettingsProvider.select((s) => s.gpsBannerEnabled));
    final ad = _ad;
    if (ad == null || !_loaded) return const SizedBox.shrink();
    return Container(
      color: Colors.black,
      alignment: Alignment.center,
      width: double.infinity,
      height: ad.size.height.toDouble(),
      child: SizedBox(width: ad.size.width.toDouble(), height: ad.size.height.toDouble(), child: AdWidget(ad: ad)),
    );
  }
}
