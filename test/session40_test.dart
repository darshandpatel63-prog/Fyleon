import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/features/editor/caret_tools.dart';

void main() {
  group('matching bracket', () {
    test('forward, backward, nested', () {
      const t = 'a(b[c]{d})e';
      expect(findMatchingBracket(t, 1), 9); // ( -> )
      expect(findMatchingBracket(t, 9), 1);
      expect(findMatchingBracket(t, 3), 5); // [ -> ]
      expect(findMatchingBracket(t, 6), 8); // { -> }
      expect(findMatchingBracket(t, 10), 1); // caret right after ) looks at the char before
    });
    test('no bracket or unmatched', () {
      expect(findMatchingBracket('abc', 1), -1);
      expect(findMatchingBracket('(abc', 0), -1);
      expect(findMatchingBracket('', 0), -1);
    });
  });

  group('caret moves', () {
    const t = 'abcd\nef\nghijk';
    test('horizontal clamps', () {
      expect(moveHorizontal(t, 0, -1), 0);
      expect(moveHorizontal(t, t.length, 1), t.length);
      expect(moveHorizontal(t, 2, 1), 3);
    });
    test('down keeps column, clamps to short line', () {
      expect(moveVertical(t, 3, 1), 7); // col 3 on line 1 has only 2 chars -> end of "ef"
      expect(moveVertical(t, 1, 1), 6); // col 1 -> 'f' position (index 6)
      expect(moveVertical(t, 1, 2), 9);
    });
    test('up and limits', () {
      expect(moveVertical(t, 10, -1), 7); // col 2 of line 3 -> end of the 2-char line 2
      expect(moveVertical(t, 2, -1), 2); // already on first line
      expect(moveVertical(t, t.length, 1), t.length);
      expect(moveVertical(t, 5, -1), 0); // start of line 2 (col 0) -> start of line 1
    });
  });
}
