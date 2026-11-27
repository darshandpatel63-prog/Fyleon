import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/remote/remote_settings.dart';
import '../../shared/widgets/animations.dart';
import '../ads/ad_service.dart';
import '../files/presentation/home_screen.dart';
import 'legal_actions.dart';
import 'legal_links.dart';
import 'legal_state.dart';

/// Shown ONCE, the first time Fyleon is opened (and again only if the documents change and [legalVersion] is raised).
/// The user reads (opens) the Terms, Privacy Policy and Disclaimer and confirms. Nothing that needs the network
/// (ads, remote settings) is started before this is accepted.
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});

  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  bool _agree = false;
  bool _busy = false;

  Future<void> _accept() async {
    if (!_agree || _busy) return;
    setState(() => _busy = true);
    await ref.read(legalConsentProvider).accept();
    // now (and only now) the network parts may start
    unawaited(ref.read(remoteSettingsProvider.notifier).refresh());
    unawaited(ref.read(adServiceProvider).init());
    if (!mounted) return;
    Navigator.of(context).pushReplacement(fadeSlideRoute(const HomeScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 12),
                children: [
                  Center(child: Image.asset('assets/icon/icon_foreground.png', width: 96, height: 96)),
                  const SizedBox(height: 8),
                  Text('Welcome to ${AppConstants.appName}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  Text(
                    'Before you start, please read these three documents. Tap each one to open it.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 18),
                  for (final l in LegalLinks.mustRead)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: CircleAvatar(backgroundColor: cs.primaryContainer, child: Icon(l.icon, color: cs.onPrimaryContainer)),
                        title: Text(l.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(l.subtitle),
                        trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                        onTap: () => openLegalUrl(context, l.url),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    'Fyleon is free and shows ads. It keeps your files on your phone. You can read more on the Advertising disclosure and Data safety pages (Settings > Legal & support).',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  Wrap(spacing: 4, children: [
                    TextButton(onPressed: () => openLegalUrl(context, LegalLinks.advertising), child: const Text('Advertising disclosure')),
                    TextButton(onPressed: () => openLegalUrl(context, LegalLinks.dataSafety), child: const Text('Data safety')),
                  ]),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
              child: Column(
                children: [
                  CheckboxListTile(
                    value: _agree,
                    onChanged: (v) => setState(() => _agree = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text('I have read and I agree to the Terms of Service, the Privacy Policy and the Disclaimer.', style: TextStyle(fontSize: 13.5)),
                  ),
                  Row(
                    children: [
                      TextButton(onPressed: _busy ? null : () => SystemNavigator.pop(), child: const Text('Exit')),
                      const Spacer(),
                      FilledButton(
                        onPressed: _agree && !_busy ? _accept : null,
                        child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Agree and continue'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
