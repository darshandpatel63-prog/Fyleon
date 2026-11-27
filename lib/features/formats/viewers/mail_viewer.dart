import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/native/native_bridge.dart';
import '../../../core/utils/format.dart';
import '../../../core/utils/platform_utils.dart';
import '../../../shared/widgets/animations.dart';
import '../../files/domain/file_item.dart';
import '../../viewer/viewer_screen.dart';
import '../format_scaffold.dart';
import '../parsers/mime_parser.dart';

Future<List<MailMessage>> _load(String path) async {
  final text = latin1.decode(await File(path).readAsBytes());
  final lower = path.toLowerCase();
  if (lower.endsWith('.mbox')) return parseMbox(text);
  return [parseEml(text)];
}

/// .eml / .mbox / .mht: mailbox list (mbox) -> message with headers, body (HTML safely, remote pictures blocked), attachments.
class MailScreen extends StatelessWidget {
  const MailScreen({super.key, required this.item});

  final FileItem item;

  @override
  Widget build(BuildContext context) {
    return FormatScaffold(
      item: item,
      body: FormatLoader<List<MailMessage>>(
        load: () => compute(_load, item.path),
        builder: (context, mails) {
          if (mails.isEmpty) return const FormatMessage(icon: Icons.mail_outline_rounded, text: 'No messages in this file.');
          if (mails.length == 1) return MailBody(mail: mails.first);
          return ListView.separated(
            itemCount: mails.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final m = mails[i];
              return ListTile(
                leading: const Icon(Icons.mail_rounded),
                title: Text(m.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${m.from}\n${m.date}', maxLines: 2, overflow: TextOverflow.ellipsis),
                isThreeLine: true,
                trailing: m.attachments.isEmpty ? null : const Icon(Icons.attach_file_rounded),
                onTap: () => Navigator.of(context).push(fadeSlideRoute(Scaffold(appBar: AppBar(title: Text(m.subject, maxLines: 1)), body: MailBody(mail: m)))),
              );
            },
          );
        },
      ),
    );
  }
}

class MailBody extends StatefulWidget {
  const MailBody({super.key, required this.mail});

  final MailMessage mail;

  @override
  State<MailBody> createState() => _MailBodyState();
}

class _MailBodyState extends State<MailBody> {
  bool _html = true;
  bool _remote = false;
  WebViewController? _web;

  MailMessage get m => widget.mail;

  @override
  void initState() {
    super.initState();
    _html = m.html != null && (isAndroid || isIOS);
    if (_html) _loadHtml();
  }

  void _loadHtml() {
    final safe = safeMailHtml(m.html!, m.attachments, allowRemote: _remote);
    final page = '<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
        '<style>body{font-family:sans-serif;margin:12px;word-wrap:break-word}img{max-width:100%;height:auto}</style></head><body>$safe</body></html>';
    final c = _web ??
        (WebViewController()
          ..setJavaScriptMode(JavaScriptMode.disabled) // mail never runs scripts
          ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (r) => r.url.startsWith('data:') || r.url == 'about:blank' ? NavigationDecision.navigate : NavigationDecision.prevent)));
    c.loadHtmlString(page);
    _web = c;
  }

  Future<void> _openAttachment(MailAttachment a) async {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'mail_parts', '${DateTime.now().millisecondsSinceEpoch}'));
    dir.createSync(recursive: true);
    final safeName = a.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final f = File(p.join(dir.path, safeName));
    await f.writeAsBytes(a.bytes);
    final it = FileItem.tryFromPath(f.path);
    if (it == null || !mounted) return;
    await Navigator.of(context).push(fadeSlideRoute(ViewerScreen(item: it)));
  }

  Future<void> _saveAttachment(MailAttachment a) async {
    final dir = Directory(p.join((await getTemporaryDirectory()).path, 'mail_save'));
    dir.createSync(recursive: true);
    final f = File(p.join(dir.path, a.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')));
    await f.writeAsBytes(a.bytes);
    final dest = await NativeBridge.instance.saveToDownloads(f.path, sub: 'Fyleon/Mail');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(dest == null ? 'Could not save the attachment.' : 'Saved in Download/Fyleon/Mail')));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(m.subject, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        SelectableText('From: ${m.from}', style: const TextStyle(fontSize: 13)),
        if (m.to.isNotEmpty) SelectableText('To: ${m.to}', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
        if (m.cc.isNotEmpty) SelectableText('Cc: ${m.cc}', style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
        if (m.date.isNotEmpty) Text(m.date, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        if (m.attachments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final a in m.attachments)
                  InputChip(
                    avatar: const Icon(Icons.attach_file_rounded, size: 18),
                    label: Text('${a.name} (${formatSize(a.bytes.length)})'),
                    onPressed: () => _openAttachment(a),
                    onDeleted: () => _saveAttachment(a),
                    deleteIcon: const Icon(Icons.download_rounded, size: 18),
                    deleteButtonTooltipMessage: 'Save to Download',
                  ),
              ],
            ),
          ),
        if (m.html != null && m.text != null)
          Row(
            children: [
              ChoiceChip(label: const Text('Formatted'), selected: _html, onSelected: (_) => setState(() {
                _html = true;
                _loadHtml();
              })),
              const SizedBox(width: 8),
              ChoiceChip(label: const Text('Plain text'), selected: !_html, onSelected: (_) => setState(() => _html = false)),
            ],
          ),
        if (_html && !_remote)
          TextButton.icon(
            onPressed: () => setState(() {
              _remote = true;
              _loadHtml();
            }),
            icon: const Icon(Icons.image_rounded),
            label: const Text('Show pictures from the internet'),
          ),
      ],
    );
    if (_html && _web != null) {
      return Column(
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: head),
          const Divider(height: 1),
          Expanded(child: WebViewWidget(controller: _web!)),
        ],
      );
    }
    final body = m.text ?? (m.html?.replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '').replaceAll(RegExp(r'<br\s*/?>|</p>', caseSensitive: false), '\n').replaceAll(RegExp(r'<[^>]+>'), '') ?? '');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [head, const Divider(height: 24), SelectableText(body.trim(), style: const TextStyle(fontSize: 15, height: 1.5))],
    );
  }
}
