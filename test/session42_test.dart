import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/codestudio/zipws/zip_workspace.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);

ZipSnapshot sample() => ZipSnapshot(
      ['index.html', 'css/', 'css/app.css', 'src/main.dart', 'src/util/a.txt'],
      [b('<h1>hi</h1>'), Uint8List(0), b('body{}'), b('void main(){}'), b('A')],
    );

/// Creates a real ZIP file on disk from a snapshot.
File makeZip(Directory d, String name, ZipSnapshot s) {
  final f = File('${d.path}/$name');
  f.writeAsBytesSync(encodeZip(s));
  return f;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fyleon_zipws_'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('names', () {
    test('safe and unsafe', () {
      expect(cleanZipName('a/b.txt'), 'a/b.txt');
      expect(cleanZipName('./a\\b.txt'), 'a/b.txt');
      expect(cleanZipName('dir/'), 'dir/');
      expect(cleanZipName('../x'), isNull);
      expect(cleanZipName('a/../../x'), isNull);
      expect(cleanZipName('/abs'), isNull);
      expect(cleanZipName('C:/x'), isNull);
      expect(cleanZipName(''), isNull);
    });
  });

  group('load and browse', () {
    test('round trip from a real file', () {
      final f = makeZip(dir, 'a.zip', sample());
      final ws = ZipWorkspace(loadZipSnapshot(f.path));
      expect(ws.filePaths.toSet(), {'index.html', 'css/app.css', 'src/main.dart', 'src/util/a.txt'});
      expect(ws.dirPaths, containsAll(['css', 'src', 'src/util']));
      expect(String.fromCharCodes(ws.read('css/app.css')!), 'body{}');
      expect(ws.hasChanges, isFalse);
    });

    test('children: folders first, then files', () {
      final ws = ZipWorkspace(sample());
      expect(ws.children('').map((n) => n.name), ['css', 'src', 'index.html']);
      expect(ws.children('src').map((n) => n.name), ['util', 'main.dart']);
      expect(ws.children('src').first.isDir, isTrue);
    });

    test('a file that is not a ZIP is refused, never shown as an empty ZIP', () {
      final f = File('${dir.path}/fake.zip')..writeAsStringSync('this is not a zip file, just some text that is long enough');
      expect(() => loadZipSnapshot(f.path), throwsA(isA<FormatException>()));
      final tiny = File('${dir.path}/tiny.zip')..writeAsBytesSync([1, 2, 3]);
      expect(() => loadZipSnapshot(tiny.path), throwsA(isA<FormatException>()));
    });

    test('refuses unsafe or duplicate entries instead of losing them', () {
      final bad = makeZip(dir, 'bad.zip', ZipSnapshot(['ok.txt', '../evil.txt'], [b('1'), b('2')]));
      expect(() => loadZipSnapshot(bad.path), throwsA(isA<FormatException>()));
    });
  });

  group('editing', () {
    test('write, modify, delete, summary', () {
      final ws = ZipWorkspace(sample());
      ws.write('new.txt', b('n'));
      ws.write('index.html', b('<h1>changed</h1>'));
      ws.delete('css');
      final s = ws.summary();
      expect(s.added, ['new.txt']);
      expect(s.modified, ['index.html']);
      expect(s.deleted, ['css/app.css']);
      expect(ws.hasChanges, isTrue);
      expect(ws.exists('css'), isFalse);
    });

    test('writing the same bytes again is not a change', () {
      final ws = ZipWorkspace(sample());
      ws.write('index.html', b('<h1>hi</h1>'));
      expect(ws.hasChanges, isFalse);
    });

    test('rename file and folder; refuses existing target and bad names', () {
      final ws = ZipWorkspace(sample());
      ws.rename('index.html', 'home.html');
      expect(ws.read('home.html'), isNotNull);
      expect(ws.read('index.html'), isNull);
      ws.rename('src', 'code');
      expect(ws.filePaths, containsAll(['code/main.dart', 'code/util/a.txt']));
      expect(() => ws.rename('home.html', 'css/app.css'), throwsA(isA<FormatException>()));
      expect(() => ws.rename('home.html', '../x'), throwsA(isA<FormatException>()));
      expect(ws.read('home.html'), isNotNull); // a failed rename keeps the file
      expect(() => ws.rename('code', 'code/inner'), throwsA(isA<FormatException>()));
    });

    test('file cannot replace a folder or sit inside a file', () {
      final ws = ZipWorkspace(sample());
      expect(() => ws.write('css', b('x')), throwsA(isA<FormatException>()));
      expect(() => ws.write('index.html/inner.txt', b('x')), throwsA(isA<FormatException>()));
      expect(() => ws.write('../x', b('x')), throwsA(isA<FormatException>()));
    });

    test('empty folder survives encoding', () {
      final ws = ZipWorkspace(sample());
      ws.makeDir('empty/inside');
      final snap = ws.toSnapshot();
      expect(snap.names, contains('empty/inside/'));
      final reloaded = ZipWorkspace(loadZipSnapshot(makeZip(dir, 'e.zip', snap).path));
      expect(reloaded.dirPaths, contains('empty/inside'));
    });
  });

  group('safe saving', () {
    test('update the same ZIP: new content, backup made, no temp file left', () async {
      final f = makeZip(dir, 'site.zip', sample());
      final originalBytes = f.readAsBytesSync();
      final ws = ZipWorkspace(loadZipSnapshot(f.path));
      ws.write('index.html', b('<h1>v2</h1>'));
      ws.write('added.txt', b('x'));
      final snap = ws.toSnapshot();
      final backup = await saveZipInPlace(f.path, encodeZip(snap), snap, backupDir: '${dir.path}/backups', now: DateTime(2026, 12, 10, 9, 5, 7));
      expect(File(backup).existsSync(), isTrue);
      expect(backup, contains('site.20261210-090507.bak.zip'));
      expect(File(backup).readAsBytesSync(), originalBytes);
      expect(File('${f.path}.fyleon-tmp').existsSync(), isFalse);
      final after = ZipWorkspace(loadZipSnapshot(f.path));
      expect(String.fromCharCodes(after.read('index.html')!), '<h1>v2</h1>');
      expect(after.read('added.txt'), isNotNull);
    });

    test('a corrupt result never replaces the original', () async {
      final f = makeZip(dir, 'keep.zip', sample());
      final before = f.readAsBytesSync();
      final snap = ZipWorkspace(loadZipSnapshot(f.path)).toSnapshot();
      await expectLater(saveZipInPlace(f.path, Uint8List.fromList([1, 2, 3, 4]), snap), throwsA(isA<FormatException>()));
      expect(f.readAsBytesSync(), before);
      expect(File('${f.path}.fyleon-tmp').existsSync(), isFalse);
    });

    test('verification catches a ZIP that differs from the workspace', () {
      final ws = ZipWorkspace(sample());
      final bytes = encodeZip(ws.toSnapshot());
      ws.write('index.html', b('other'));
      expect(verifyZipBytes(bytes, ws.toSnapshot()), isNotNull);
      expect(verifyZipBytes(bytes, ZipWorkspace(sample()).toSnapshot()), isNull);
    });

    test('save as: new file, refuses to overwrite', () async {
      final ws = ZipWorkspace(sample());
      final snap = ws.toSnapshot();
      final target = '${dir.path}/copy.zip';
      await saveZipAs(target, encodeZip(snap), snap);
      expect(File(target).existsSync(), isTrue);
      await expectLater(saveZipAs(target, encodeZip(snap), snap), throwsA(isA<FormatException>()));
    });

    test('extract writes inside the folder only', () {
      final ws = ZipWorkspace(sample());
      ws.makeDir('emptydir');
      final out = '${dir.path}/out';
      expect(ws.extractTo(out), 4);
      expect(File('$out/css/app.css').readAsStringSync(), 'body{}');
      expect(Directory('$out/emptydir').existsSync(), isTrue);
    });
  });
}
