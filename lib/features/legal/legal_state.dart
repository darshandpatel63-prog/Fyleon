import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/prefs.dart';

/// Version of the terms the user agreed to. Raise it ONLY when the documents change in a way that needs a new
/// agreement; the screen then appears once more. Normal app updates never show it again.
const legalVersion = 1;

/// Remembers (on this phone only) that the user agreed to the Terms, Privacy Policy and Disclaimer.
class LegalConsent {
  LegalConsent(this._ref);

  final Ref _ref;
  static const _keyVersion = 'legal_accepted_version_v1';
  static const _keyWhen = 'legal_accepted_at_v1';

  bool get accepted => (_ref.read(sharedPrefsProvider).getInt(_keyVersion) ?? 0) >= legalVersion;

  DateTime? get acceptedAt {
    final ms = _ref.read(sharedPrefsProvider).getInt(_keyWhen);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> accept() async {
    final p = _ref.read(sharedPrefsProvider);
    await p.setInt(_keyVersion, legalVersion);
    await p.setInt(_keyWhen, DateTime.now().millisecondsSinceEpoch);
  }
}

final legalConsentProvider = Provider<LegalConsent>((ref) => LegalConsent(ref));
