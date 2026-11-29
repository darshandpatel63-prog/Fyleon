import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_service.dart';

/// Session 25: a LARGE native ad (media area 16:9 when the creative allows it, picture OR video) for the music player
/// and the export screens. AdMob draws the "Ad" label and AdChoices itself (template "medium").
/// - invisible until loaded: no empty frame, no reserved gap; no internet / no fill / no consent = nothing is drawn
/// - a video starts MUTED and never takes audio focus from the music (blueprint 4.3)
/// - the ad's own click area is the AdWidget only: it never sits on or behind a player control
/// - loaded once per widget, never reloaded while the user is using the screen
class NativeMediaAd extends ConsumerStatefulWidget {
  const NativeMediaAd({super.key, this.onLoadedChanged});

  /// Called with true when an ad is showing, false when there is none (the screen may use the space otherwise).
  final ValueChanged<bool>? onLoadedChanged;

  @override
  ConsumerState<NativeMediaAd> createState() => _NativeMediaAdState();
}

class _NativeMediaAdState extends ConsumerState<NativeMediaAd> {
  NativeAd? _ad;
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
    if (!mounted || !ads.initialized || !ads.nativeAllowed) return;
    final ad = NativeAd(
      adUnitId: ads.ids.native,
      request: const AdRequest(),
      nativeAdOptions: NativeAdOptions(
        mediaAspectRatio: MediaAspectRatio.landscape,
        videoOptions: VideoOptions(startMuted: true),
      ),
      nativeTemplateStyle: NativeTemplateStyle(templateType: TemplateType.medium),
      listener: NativeAdListener(
        onAdLoaded: (_) {
          if (!mounted) return;
          setState(() => _loaded = true);
          widget.onLoadedChanged?.call(true);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (!mounted) return;
          setState(() => _ad = null);
          widget.onLoadedChanged?.call(false);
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
    final ad = _ad;
    if (ad == null || !_loaded) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 280, maxHeight: 380),
          child: AdWidget(ad: ad),
        ),
      ),
    );
  }
}
