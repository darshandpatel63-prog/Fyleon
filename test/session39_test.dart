import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/editor/line_diff.dart';
import 'package:fyleon/features/editor/local_history.dart';

void main() {
  group('line diff', () {
    test('identical text', () {
      final d = diffLines('a\nb', 'a\nb');
      expect(d.identical, isTrue);
      expect(d.lines.length, 2);
    });

    test('added and removed lines', () {
      final d = diffLines('a\nb\nc', 'a\nx\nc\nd');
      expect(d.removed, 1);
      expect(d.added, 2);
      expect(d.lines.where((l) => l.kind == DiffKind.removed).single.text, 'b');
      expect(d.lines.map((l) => l.text).where((t) => t == 'a' || t == 'c').length, 2);
    });

    test('empty to text and text to empty', () {
      expect(diffLines('', 'a\nb').added, 2);
      expect(diffLines('a', '').removed, 1);
    });

    test('too large is reported, never hangs', () {
      final big1 = List.generate(3000, (i) => 'a$i').join('\n');
      final big2 = List.generate(3000, (i) => 'b$i').join('\n');
      expect(diffLines(big1, big2).tooLarge, isTrue);
    });

    test('small edit in a big file is fast (prefix/suffix cut)', () {
      final lines = List.generate(5000, (i) => 'line $i');
      final changed = [...lines]..[2500] = 'CHANGED';
      final d = diffLines(lines.join('\n'), changed.join('\n'));
      expect(d.tooLarge, isFalse);
      expect(d.added, 1);
      expect(d.removed, 1);
    });
  });

  group('local history', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('fyleon_hist_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('keeps versions newest first, no duplicates', () async {
      final h = LocalHistory(dir);
      expect(await h.snapshot('/x/a.txt', 'one'), isTrue);
      expect(await h.snapshot('/x/a.txt', 'one'), isFalse);
      expect(await h.snapshot('/x/a.txt', 'two'), isTrue);
      final l = await h.list('/x/a.txt');
      expect(l.length, 2);
      expect(await h.read(l.first), 'two');
      expect(await h.read(l.last), 'one');
    });

    test('files are separate; empty text is ignored', () async {
      final h = LocalHistory(dir);
      await h.snapshot('/x/a.txt', 'A');
      await h.snapshot('/x/b.txt', 'B');
      expect(await h.snapshot('/x/c.txt', ''), isFalse);
      expect((await h.list('/x/a.txt')).length, 1);
      expect((await h.list('/x/c.txt')), isEmpty);
    });

    test('prunes to the newest N versions', () async {
      final h = LocalHistory(dir, keep: 3);
      for (var i = 0; i < 6; i++) {
        await h.snapshot('/x/a.txt', 'v$i');
      }
      final l = await h.list('/x/a.txt');
      expect(l.length, 3);
      expect(await h.read(l.first), 'v5');
      expect(await h.read(l.last), 'v3');
    });
  });
}
