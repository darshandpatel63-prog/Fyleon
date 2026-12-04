import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/remote/remote_settings.dart';
import '../ads/ad_service.dart';
import 'edit_logic.dart';

/// Session 33 (Music phase M8): the full-screen ad after a SAVED edit or merge. It is only considered when the owner LEAVES the
/// result screen (the file already exists, nothing is waiting), on every Nth saved result, and AdService keeps the cooldown
/// so ads never come back-to-back. Never during saving.
class ExportAds {
  ExportAds(this._ref);

  final Ref _ref;
  int _saved = 0;
  int _shownFor = 0;

  void onSaved() => _saved++;

  void onResultClosed() {
    if (_saved == 0 || _saved == _shownFor) return;
    _shownFor = _saved;
    final r = _ref.read(remoteSettingsProvider);
    final due = exportInterstitialDue(enabled: r.editorInterstitialEnabled && r.interstitialEnabled, saved: _saved, every: r.editorInterstitialEvery);
    if (due) _ref.read(adServiceProvider).tryShowInterstitial(minGapSeconds: r.editorInterstitialCooldownSeconds);
  }
}

final exportAdsProvider = Provider<ExportAds>((ref) => ExportAds(ref));
