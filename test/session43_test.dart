import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/codestudio/bugs/project_scan.dart';
import 'package:fyleon/features/codestudio/zipws/zip_workspace.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  group('YAML checks', () {
    test('tabs are errors', () {
      final r = lintYaml('a:\n\tb: 1');
      expect(r.single.error, isTrue);
      expect(r.single.line, 2);
    });

    test('duplicate key in the same mapping is a warning', () {
      final r = lintYaml('a: 1\nb: 2\na: 3');
      expect(r.single.line, 3);
      expect(r.single.error, isFalse);
      expect(r.single.message, contains('Duplicate key "a"'));
    });

    test('same key in different mappings and list items is fine', () {
      expect(lintYaml('a:\n  x: 1\nb:\n  x: 2'), isEmpty);
      expect(lintYaml('steps:\n  - name: x\n    run: y\n  - name: z\n    run: w'), isEmpty);
    });

    test('block scalar content is not read as keys', () {
      expect(lintYaml('run: |\n  a: 1\n  a: 2\nb: x'), isEmpty);
    });

    test('GitHub workflow needs on and jobs', () {
      expect(lintYaml('name: x\n', workflow: true).length, 2);
      expect(lintYaml('on: push\njobs:\n  a:\n    runs-on: x\n', workflow: true), isEmpty);
    });
  });

  group('links', () {
    test('resolve local links', () {
      expect(resolveLocalLink('css/a.css', 'index.html'), 'css/a.css');
      expect(resolveLocalLink('../img/x.png', 'pages/about.html'), 'img/x.png');
      expect(resolveLocalLink('/img/x.png', 'pages/about.html'), 'img/x.png');
      expect(resolveLocalLink('a.html?x=1#y', 'index.html'), 'a.html');
      expect(resolveLocalLink('img/my%20pic.png', 'index.html'), 'img/my pic.png');
      expect(resolveLocalLink('../../x', 'index.html'), '');
    });

    test('not local files', () {
      for (final l in ['https://x.com', '//cdn.x.com/a.js', '#top', 'mailto:a@b.c', 'data:image/png;base64,AAA', 'javascript:void(0)', '{{ url }}', '']) {
        expect(resolveLocalLink(l, 'index.html'), isNull, reason: l);
      }
    });
  });

  group('lintFile', () {
    test('missing linked files in html and css', () {
      final html = '<html><body><a href="https://x.com">x</a><img src="a.png"><link href="css/s.css"></body></html>';
      final r = lintFile('index.html', html, exists: {'css/s.css'}.contains);
      final missing = r.where((p) => p.message.startsWith('File not found'));
      expect(missing.length, 1);
      expect(missing.single.message, contains('a.png'));
      expect(missing.single.error, isFalse);
      final css = lintFile('style.css', ".a{background:url('img/bg.png')} .b{background:url(data:image/png;base64,AAA)}", exists: (_) => false);
      expect(css.where((p) => p.message.startsWith('File not found')).length, 1);
    });

    test('merge conflict markers', () {
      final r = lintFile('notes.txt', 'a\n<<<<<<< HEAD\nx\n=======\ny\n>>>>>>> branch\n', exists: (_) => true);
      expect(r.map((p) => p.line), [2, 6]);
    });

    test('broken json still found through the existing checks', () {
      expect(lintFile('data.json', '{"a":}', exists: (_) => true), isNotEmpty);
    });
  });

  group('reports', () {
    test('worst files first, clean files not listed', () {
      final r = scanTexts({
        'ok.txt': 'fine',
        'warn.yml': 'a: 1\na: 2',
        'bad.yml': 'a:\n\tb: 1',
      }, exists: (_) => true);
      expect(r.files.map((f) => f.path), ['bad.yml', 'warn.yml']);
      expect(r.scanned, 3);
      expect(r.errors, 1);
      expect(r.warnings, 1);
      expect(r.of('ok.txt'), isNull);
    });

    test('project on disk: ignores node_modules and binary files', () {
      final d = Directory.systemTemp.createTempSync('fyleon_scan_');
      try {
        File('${d.path}/index.html').writeAsStringSync('<html><body><img src="missing.png"></body></html>');
        File('${d.path}/data.json').writeAsStringSync('{"a":}');
        File('${d.path}/ok.txt').writeAsStringSync('hello');
        File('${d.path}/pic.png').writeAsBytesSync([0, 1, 2]);
        Directory('${d.path}/node_modules').createSync();
        File('${d.path}/node_modules/x.json').writeAsStringSync('{"a":}');
        final r = scanProjectOnDisk(d.path);
        expect(r.files.map((f) => f.path).toSet(), {'index.html', 'data.json'});
        expect(r.scanned, 3);
      } finally {
        d.deleteSync(recursive: true);
      }
    });

    test('zip workspace: scans unsaved state, links resolved inside the zip', () {
      final ws = ZipWorkspace(ZipSnapshot(
        ['index.html', 'style.css'],
        [b('<html><head><link href="style.css"><script src="gone.js"></script></head><body></body></html>'), b('body{}')],
      ));
      var r = scanZipWorkspace(ws);
      expect(r.of('index.html')!.problems.where((p) => p.message.startsWith('File not found')).single.message, contains('gone.js'));
      ws.write('gone.js', b('1'));
      r = scanZipWorkspace(ws);
      expect(r.of('index.html')?.problems.where((p) => p.message.startsWith('File not found')) ?? const [], isEmpty);
    });
  });
}
