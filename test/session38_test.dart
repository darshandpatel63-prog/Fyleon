import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/codestudio/core/open_tabs.dart';
import 'package:fyleon/features/codestudio/core/project_search.dart';
import 'package:fyleon/features/codestudio/core/project_store.dart';
import 'package:fyleon/features/codestudio/core/project_tree.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('fyleon_proj_');
    File('${root.path}/index.html').writeAsStringSync('<h1>Hello World</h1>\nsecond line');
    File('${root.path}/app.js').writeAsStringSync('console.log("hello");');
    File('${root.path}/image.png').writeAsBytesSync([0, 1, 2, 0, 3]);
    File('${root.path}/.secret').writeAsStringSync('hello');
    Directory('${root.path}/src').createSync();
    File('${root.path}/src/main.dart').writeAsStringSync('void main() {\n  print("HELLO");\n}');
    Directory('${root.path}/node_modules').createSync();
    File('${root.path}/node_modules/lib.js').writeAsStringSync('hello');
    Directory('${root.path}/.git').createSync();
    File('${root.path}/.git/config').writeAsStringSync('hello');
  });

  tearDown(() => root.deleteSync(recursive: true));

  group('project tree', () {
    test('lists one folder: folders first, ignored + hidden skipped', () async {
      final list = await listFolder(root.path);
      expect(list.map((n) => n.name), ['src', 'app.js', 'image.png', 'index.html']);
      expect(list.first.isDir, isTrue);
    });

    test('hidden files can be shown, ignored folders never', () async {
      final list = await listFolder(root.path, showHidden: true);
      expect(list.map((n) => n.name), containsAll(['.secret', 'src']));
      expect(list.map((n) => n.name), isNot(contains('.git')));
      expect(list.map((n) => n.name), isNot(contains('node_modules')));
    });

    test('editable names', () {
      expect(isEditableName('main.dart'), isTrue);
      expect(isEditableName('.gitignore'), isTrue);
      expect(isEditableName('Makefile'), isTrue);
      expect(isEditableName('photo.png'), isFalse);
      expect(isEditableName('archive.zip'), isFalse);
    });
  });

  group('open tabs', () {
    test('open, activate, close', () {
      final t = OpenTabs();
      expect(t.open('/a'), isTrue);
      expect(t.open('/b'), isTrue);
      expect(t.active, 1);
      expect(t.open('/a'), isTrue); // already open: only activates
      expect(t.paths, ['/a', '/b']);
      expect(t.active, 0);
      t.close('/a');
      expect(t.paths, ['/b']);
      expect(t.activePath, '/b');
      t.close('/b');
      expect(t.activePath, isNull);
    });

    test('tab limit', () {
      final t = OpenTabs(maxTabs: 2);
      expect(t.open('/a'), isTrue);
      expect(t.open('/b'), isTrue);
      expect(t.open('/c'), isFalse);
      expect(t.paths.length, 2);
    });

    test('closing a left tab keeps the same file active', () {
      final t = OpenTabs()..open('/a')..open('/b')..open('/c');
      expect(t.activePath, '/c');
      t.close('/a');
      expect(t.activePath, '/c');
    });

    test('rename and delete folder', () {
      final t = OpenTabs()..open('/p/a.txt')..open('/p/sub/b.txt')..open('/q/c.txt');
      t.rename('/q/c.txt', '/q/d.txt');
      expect(t.paths.last, '/q/d.txt');
      final gone = t.closeUnder('/p', '/');
      expect(gone.length, 2);
      expect(t.paths, ['/q/d.txt']);
    });
  });

  group('search', () {
    test('finds text, case-insensitive, skips binary / ignored / hidden-folder files', () async {
      final hits = await searchProject(root.path, 'hello');
      final names = hits.map((h) => h.path.split('/').last).toSet();
      expect(names, containsAll(['index.html', 'app.js', 'main.dart']));
      expect(names.contains('lib.js'), isFalse);
      expect(names.contains('config'), isFalse);
      expect(names.contains('image.png'), isFalse);
      final main = hits.firstWhere((h) => h.path.endsWith('main.dart'));
      expect(main.line, 2);
    });

    test('case sensitive, empty query, hit limit', () async {
      expect((await searchProject(root.path, 'HELLO', caseSensitive: true)).length, 1);
      expect(await searchProject(root.path, '   '), isEmpty);
      expect((await searchProject(root.path, 'hello', maxHits: 1)).length, 1);
    });

    test('cancel stops the search', () async {
      final hits = await searchProject(root.path, 'hello', cancelled: () => true);
      expect(hits, isEmpty);
    });
  });

  group('recent projects', () {
    test('newest first, no duplicates, max 8', () {
      var l = <String>[];
      for (var i = 0; i < 10; i++) {
        l = pushRecentProject(l, '/p$i');
      }
      expect(l.length, 8);
      expect(l.first, '/p9');
      l = pushRecentProject(l, '/p5');
      expect(l.first, '/p5');
      expect(l.where((x) => x == '/p5').length, 1);
    });

    test('project name', () {
      expect(projectNameOf('/storage/emulated/0/MySite'), 'MySite');
      expect(projectNameOf('/a/b/'), 'b');
    });
  });
}
