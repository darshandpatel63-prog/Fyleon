import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/utils/platform_utils.dart';
import '../../shared/widgets/animations.dart';
import '../files/domain/file_item.dart';
import '../viewer/text_viewer.dart';
import 'local_server.dart';
import 'preview_support.dart';

enum PreviewDevice { phone, tablet, desktop }

extension PreviewDeviceX on PreviewDevice {
  String get label {
    switch (this) {
      case PreviewDevice.phone:
        return 'Phone';
      case PreviewDevice.tablet:
        return 'Tablet';
      case PreviewDevice.desktop:
        return 'Desktop';
    }
  }

  double get width {
    switch (this) {
      case PreviewDevice.phone:
        return 390;
      case PreviewDevice.tablet:
        return 820;
      case PreviewDevice.desktop:
        return 1280;
    }
  }

  IconData get icon {
    switch (this) {
      case PreviewDevice.phone:
        return Icons.smartphone_rounded;
      case PreviewDevice.tablet:
        return Icons.tablet_mac_rounded;
      case PreviewDevice.desktop:
        return Icons.desktop_windows_rounded;
    }
  }
}

const _desktopUserAgent =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';

/// Live preview for HTML, SVG and Markdown. Works with relative CSS/JS/images
/// because the project folder is served by a local server on this device.
class PreviewScreen extends StatefulWidget {
  const PreviewScreen({super.key, required this.path, this.liveText, this.codeItem, this.root, this.embedded = false});

  final String path;

  /// Site root (Code Studio project folder). Then /css/app.css, other pages and links between pages work like on a real site.
  /// When null the folder of the file is the root (old behaviour).
  final String? root;

  /// Shown inside Code Studio beside the editor (no back arrow, no Code button).
  final bool embedded;

  /// Set when the preview was opened INSTEAD of the code (Settings > Open as preview):
  /// shows a "Code" button (app bar + floating) that opens the code viewer (with Edit).
  final FileItem? codeItem;

  /// Unsaved editor text (shown instead of the file on disk).
  final String? liveText;

  @override
  State<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends State<PreviewScreen> {
  LocalPreviewServer? _server;
  WebViewController? _web;
  PreviewDevice _device = PreviewDevice.phone;
  String? _error;
  int _progress = 0;
  final _console = ConsoleBuffer();
  bool _consoleOpen = false;
  bool _live = true;
  String _currentUrl = '';

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _server?.stop();
    super.dispose();
  }

  Future<void> _start() async {
    if (!(isAndroid || isIOS)) {
      setState(() => _error = 'Web preview is available on Android and iOS for now.\nDesktop preview comes with the desktop apps.');
      return;
    }
    try {
      final ext = extensionOf(p.basename(widget.path));
      final dir = widget.root ?? p.dirname(widget.path);
      final name = p.relative(widget.path, from: dir).replaceAll('\\', '/'); // decoded, "/" separators
      final server = LocalPreviewServer(dir, spaFallback: widget.root != null && File(p.join(dir, 'index.html')).existsSync(), liveReload: _live);
      var entry = urlPathOf(dir, widget.path).substring(1);

      if (ext == 'md' || ext == 'markdown') {
        final text = widget.liveText ?? await File(widget.path).readAsString();
        entry = '__preview__.html';
        server.overrides['/$entry'] = _markdownPage(text, p.basename(name));
      } else if (widget.liveText != null) {
        server.overrides['/$name'] = widget.liveText!;
      }
      await server.start();
      _server = server;

      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.white)
        ..addJavaScriptChannel(consoleChannelName, onMessageReceived: (m) {
          final e = parseConsoleMessage(m.message);
          if (e != null && mounted) setState(() => _console.add(e));
        })
        ..setNavigationDelegate(NavigationDelegate(
          onPageStarted: (url) {
            if (mounted) setState(() => _console.clear()); // a new page = a new console
          },
          onUrlChange: (change) {
            final u = change.url;
            if (u != null && mounted) setState(() => _currentUrl = Uri.tryParse(u)?.path ?? '');
          },
          onProgress: (v) {
            if (mounted) setState(() => _progress = v);
          },
          onWebResourceError: (e) {
            if (mounted && e.isForMainFrame == true) setState(() => _error = 'Could not load the preview: ${e.description}');
          },
        ))
        ..loadRequest(Uri.parse('http://127.0.0.1:${server.port}/$entry'));
      setState(() => _web = controller);
    } catch (e) {
      setState(() => _error = 'Could not start the preview.');
    }
  }

  String _markdownPage(String text, String title) {
    final body = md.markdownToHtml(text, extensionSet: md.ExtensionSet.gitHubFlavored);
    return '''<!DOCTYPE html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$title</title>
<style>
:root{color-scheme:light dark}
body{font-family:system-ui,sans-serif;line-height:1.6;max-width:820px;margin:0 auto;padding:20px}
pre{background:rgba(127,127,127,.15);padding:12px;border-radius:8px;overflow:auto}
code{background:rgba(127,127,127,.15);padding:2px 5px;border-radius:4px}
pre code{background:none;padding:0}
blockquote{border-left:4px solid #8886;margin-left:0;padding-left:14px;color:#888}
img{max-width:100%}table{border-collapse:collapse}td,th{border:1px solid #8886;padding:6px 10px}
</style></head><body>$body</body></html>''';
  }

  /// Code view on top of the preview (Back returns here). The code viewer has Edit and its own Preview button.
  Future<void> _openCode() async {
    final item = widget.codeItem;
    if (item == null) return;
    await Navigator.of(context).push(fadeSlideRoute(TextViewerScreen(item: item)));
    // the file may have been edited: build the preview again from the file on disk
    if (!mounted) return;
    _server?.stop();
    _server = null;
    _console.clear();
    setState(() {
      _web = null;
      _error = null;
      _progress = 0;
    });
    await _start();
  }

  Future<void> _pickPage() async {
    final root = widget.root;
    final s = _server;
    final c = _web;
    if (root == null || s == null || c == null) return;
    final pages = await listSitePages(root);
    if (!mounted) return;
    if (pages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No HTML pages in this project.')));
      return;
    }
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.6),
          child: ListView(shrinkWrap: true, children: [
            for (final pg in pages) ListTile(leading: const Icon(Icons.web_rounded), title: Text(pg), onTap: () => Navigator.pop(ctx, pg)),
          ]),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    await c.loadRequest(Uri.parse('http://127.0.0.1:${s.port}/${pick.split('/').map(Uri.encodeComponent).join('/')}'));
  }

  Future<void> _setLive(bool v) async {
    setState(() => _live = v);
    _server?.liveReload = v;
  }

  Widget _consolePanel() {
    final scheme = Theme.of(context).colorScheme;
    final list = _console.entries;
    Color colorOf(ConsoleLevel l) => switch (l) {
          ConsoleLevel.error => scheme.error,
          ConsoleLevel.warn => Colors.orange,
          _ => scheme.onSurface,
        };
    return Material(
      color: scheme.surfaceContainerHigh,
      child: SizedBox(
        height: 220,
        child: Column(children: [
          ListTile(
            dense: true,
            title: Text('Console - ${_console.errorCount} errors, ${_console.warnCount} warnings'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'Copy all',
                icon: const Icon(Icons.copy_rounded, size: 20),
                onPressed: list.isEmpty ? null : () => Clipboard.setData(ClipboardData(text: _console.asText())),
              ),
              IconButton(tooltip: 'Clear', icon: const Icon(Icons.delete_sweep_rounded, size: 20), onPressed: () => setState(_console.clear)),
              IconButton(tooltip: 'Close', icon: const Icon(Icons.keyboard_arrow_down_rounded), onPressed: () => setState(() => _consoleOpen = false)),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('Nothing printed yet.'))
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (ctx, i) {
                      final e = list[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                        child: Text(
                          '${e.text}${e.source.isEmpty ? '' : '\n   ${e.source}:${e.line}'}',
                          style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: colorOf(e.level)),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }

  Future<void> _setDevice(PreviewDevice d) async {
    setState(() => _device = d);
    final c = _web;
    if (c == null) return;
    await c.setUserAgent(d == PreviewDevice.desktop ? _desktopUserAgent : null);
    await c.reload();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: widget.codeItem == null || widget.embedded
          ? null
          : FloatingActionButton.extended(
              heroTag: 'preview_code',
              onPressed: _openCode,
              icon: const Icon(Icons.code_rounded),
              label: const Text('Code'),
            ),
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        title: Text(_currentUrl.isEmpty || _currentUrl == '/__preview__.html' ? 'Preview - ${p.basename(widget.path)}' : 'Preview $_currentUrl', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (widget.codeItem != null)
            IconButton(
              tooltip: 'Show code',
              icon: const Icon(Icons.code_rounded),
              onPressed: _openCode,
            ),
          if (widget.root != null) IconButton(tooltip: 'Pages', icon: const Icon(Icons.web_rounded), onPressed: _web == null ? null : _pickPage),
          IconButton(
            tooltip: _live ? 'Auto reload on save: ON' : 'Auto reload on save: OFF',
            icon: Icon(_live ? Icons.sync_rounded : Icons.sync_disabled_rounded),
            onPressed: () => _setLive(!_live),
          ),
          IconButton(
            tooltip: 'Console',
            icon: Badge(
              isLabelVisible: _console.errorCount > 0,
              label: Text('${_console.errorCount}'),
              child: Icon(_consoleOpen ? Icons.terminal_rounded : Icons.terminal_outlined),
            ),
            onPressed: () => setState(() => _consoleOpen = !_consoleOpen),
          ),
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _web == null ? null : () => _web!.reload(),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SegmentedButton<PreviewDevice>(
              showSelectedIcon: false,
              segments: [
                for (final d in PreviewDevice.values)
                  ButtonSegment(value: d, label: Text(d.label), icon: Icon(d.icon, size: 18)),
              ],
              selected: {_device},
              onSelectionChanged: (s) => _setDevice(s.first),
            ),
          ),
        ),
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : _web == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    if (_progress < 100) LinearProgressIndicator(value: _progress / 100, minHeight: 2),
                    Expanded(
                      child: Container(
                        color: scheme.surfaceContainerHighest,
                        child: LayoutBuilder(builder: (context, box) {
                          final w = _device.width;
                          if (w <= box.maxWidth) {
                            return Center(
                              child: SizedBox(width: w, child: WebViewWidget(controller: _web!)),
                            );
                          }
                          final scale = box.maxWidth / w;
                          final virtualH = box.maxHeight / scale;
                          return FittedBox(
                            fit: BoxFit.contain,
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                              width: w,
                              height: virtualH,
                              child: WebViewWidget(controller: _web!),
                            ),
                          );
                        }),
                      ),
                    ),
                    if (_consoleOpen) _consolePanel(),
                  ],
                ),
    );
  }
}
