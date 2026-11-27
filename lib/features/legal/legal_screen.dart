import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import 'legal_actions.dart';
import 'legal_links.dart';

/// Settings > Legal & support: every page of the Fyleon website, grouped. Pages open in the phone's browser.
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Legal & support')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(
              'These pages are on the ${AppConstants.companyName} website and open in your browser.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
            ),
          ),
          for (final g in LegalLinks.groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
              child: Text(g.title.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: cs.primary)),
            ),
            for (final l in g.links)
              ListTile(
                leading: Icon(l.icon, color: cs.primary),
                title: Text(l.title),
                subtitle: Text(l.subtitle),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () => openLegalUrl(context, l.url),
              ),
          ],
          const SizedBox(height: 24),
          Center(
            child: Text('${AppConstants.appName} ${AppConstants.version}  ·  ${AppConstants.poweredBy} ${AppConstants.companyName}', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
