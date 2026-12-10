import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/preview/local_server.dart';
import 'package:fyleon/features/preview/preview_support.dart';

Future<(int, String)> get(int port, String path) async {
  final c = HttpClient();
  try {
    final r = await (await c.getUrl(Uri.parse('http://127.0.0.1:$port$path'))).close();
    final body = await r.transform(utf8.decoder).join();
    return (r.statusCode, body);
  } finally {
    c.close(force: true);
  }
}

void main() {
  group('console bridge injection', () {
    test('after <head>, else after <html>, else after doctype, else on top', () {
      expect(injectConsoleBridge('<html><head><title>x</title></head></html>').indexOf(consoleBridgeScript), '<html><head>'.length);
      expect(injectConsoleBridge('<HTML lang="en"><body></body></HTML>').startsWith('<HTML lang="en">$consoleBridgeScript'), isTrue);
      expect(injectConsoleBridge('<!DOCTYPE html>hi').startsWith('<!DOCTYPE html>$consoleBridgeScript'), isTrue);
      expect(injectConsoleBridge('<p>hi</p>').startsWith(consoleBridgeScript), isTrue);
    });
    test('<header> is not mistaken for <head>', () {
      final r = injectConsoleBridge('<html><body><header>x</header></body></html>');
      expect(r.startsWith('<html>$consoleBridgeScript'), isTrue);
    });
    test('is not injected twice', () {
      final once = injectConsoleBridge('<head></head>');
      expect(injectConsoleBridge(once), once);
    });
  });

  group('console messages', () {
    test('parse valid and invalid', () {
      final e = parseConsoleMessage('{"l":"error","t":"boom","s":"app.js","n":12}')!;
      expect(e.level, ConsoleLevel.error);
      expect(e.text, 'boom');
      expect(e.source, 'app.js');
      expect(e.line, 12);
      expect(parseConsoleMessage('not json'), isNull);
      expect(parseConsoleMessage('[1,2]'), isNull);
      expect(parseConsoleMessage('{"l":"weird","t":"x"}')!.level, ConsoleLevel.log);
    });
    test('buffer keeps the last N and counts errors', () {
      final b = ConsoleBuffer(max: 3);
      for (var i = 0; i < 5; i++) {
        b.add(ConsoleEntry(i.isEven ? ConsoleLevel.error : ConsoleLevel.log, 'm$i'));
      }
      expect(b.entries.map((e) => e.text), ['m2', 'm3', 'm4']);
      expect(b.errorCount, 2);
      expect(b.asText(), contains('[error] m2'));
    });
  });

  group('urls and routes', () {
    test('url path', () {
      expect(urlPathOf('/p', '/p/pages/about us.html'), '/pages/about%20us.html');
      expect(urlPathOf('/p', '/p/index.html'), '/index.html');
    });
    test('spa routes', () {
      expect(isSpaRoute('/about'), isTrue);
      expect(isSpaRoute('/users/5'), isTrue);
      expect(isSpaRoute('/app.js'), isFalse);
      expect(isSpaRoute('/__fyleon_version'), isFalse);
    });
  });

  group('site files + local server', () {
    late Directory root;
    HttpServerHolder? holder;

    setUp(() {
      root = Directory.systemTemp.createTempSync('fyleon_site_');
      File('${root.path}/index.html').writeAsStringSync('<html><head></head><body>home</body></html>');
      Directory('${root.path}/pages').createSync();
      File('${root.path}/pages/about.html').writeAsStringSync('<body>about</body>');
      File('${root.path}/style.css').writeAsStringSync('body{}');
      Directory('${root.path}/node_modules').createSync();
      File('${root.path}/node_modules/x.html').writeAsStringSync('hidden');
    });

    tearDown(() async {
      await holder?.server.stop();
      holder = null;
      root.deleteSync(recursive: true);
    });

    test('pages list: index first, ignored folders skipped', () async {
      expect(await listSitePages(root.path), ['index.html', 'pages/about.html']);
    });

    test('version changes after a save', () async {
      final v1 = await siteVersion(root.path);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      File('${root.path}/style.css').setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
      expect(await siteVersion(root.path), isNot(v1));
    });

    test('serves html with the bridge, other files untouched, 404, traversal blocked', () async {
      final s = LocalPreviewServer(root.path);
      await s.start();
      holder = HttpServerHolder(s);
      final home = await get(s.port, '/index.html');
      expect(home.$1, 200);
      expect(home.$2, contains('__fyleonBridge'));
      expect(home.$2, contains('home'));
      final css = await get(s.port, '/style.css');
      expect(css.$2, 'body{}');
      expect((await get(s.port, '/pages/about.html')).$2, contains('about'));
      expect((await get(s.port, '/nope.html')).$1, 404);
      expect((await get(s.port, '/%2e%2e/%2e%2e/etc/passwd')).$1, isNot(200));
      // files on disk are never changed
      expect(File('${root.path}/index.html').readAsStringSync(), isNot(contains('__fyleonBridge')));
    });

    test('unsaved text override, and live reload switch', () async {
      final s = LocalPreviewServer(root.path);
      s.overrides['/index.html'] = '<body>typed</body>';
      await s.start();
      holder = HttpServerHolder(s);
      expect((await get(s.port, '/index.html')).$2, contains('typed'));
      expect((await get(s.port, versionPath)).$2, isNot('off'));
      s.liveReload = false;
      expect((await get(s.port, versionPath)).$2, 'off');
    });

    test('single-page fallback only when enabled and only for routes without extension', () async {
      final off = LocalPreviewServer(root.path);
      await off.start();
      expect((await get(off.port, '/about')).$1, 404);
      await off.stop();
      final on = LocalPreviewServer(root.path, spaFallback: true);
      await on.start();
      holder = HttpServerHolder(on);
      final r = await get(on.port, '/about');
      expect(r.$1, 200);
      expect(r.$2, contains('home'));
      expect((await get(on.port, '/missing.js')).$1, 404);
    });
  });
}

class HttpServerHolder {
  HttpServerHolder(this.server);

  final LocalPreviewServer server;
}
