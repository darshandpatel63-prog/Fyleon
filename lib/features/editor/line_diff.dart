enum DiffKind { same, added, removed }

class DiffLine {
  const DiffLine(this.kind, this.text);

  final DiffKind kind;
  final String text;
}

class DiffResult {
  const DiffResult(this.lines, {this.tooLarge = false});

  final List<DiffLine> lines;

  /// true when the files were too big to compare line by line (then [lines] is empty).
  final bool tooLarge;

  int get added => lines.where((l) => l.kind == DiffKind.added).length;
  int get removed => lines.where((l) => l.kind == DiffKind.removed).length;
  bool get identical => !tooLarge && added == 0 && removed == 0;
}

/// Line diff (longest common subsequence). Equal start and end lines are cut off first, so normal edits are fast.
/// The middle part is limited to 2000 x 2000 lines (phone memory); above that [DiffResult.tooLarge] is true.
DiffResult diffLines(String oldText, String newText, {int maxCells = 4000000}) {
  final a = oldText.split('\n');
  final b = newText.split('\n');
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length;
  var endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final n = endA - start;
  final m = endB - start;
  if ((n + 1) * (m + 1) > maxCells) return const DiffResult([], tooLarge: true);

  // LCS table over the middle part
  final w = m + 1;
  final table = List<int>.filled((n + 1) * w, 0);
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      table[i * w + j] = a[start + i] == b[start + j] ? table[(i + 1) * w + j + 1] + 1 : (table[(i + 1) * w + j] >= table[i * w + j + 1] ? table[(i + 1) * w + j] : table[i * w + j + 1]);
    }
  }

  final out = <DiffLine>[for (var i = 0; i < start; i++) DiffLine(DiffKind.same, a[i])];
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (a[start + i] == b[start + j]) {
      out.add(DiffLine(DiffKind.same, a[start + i]));
      i++;
      j++;
    } else if (table[(i + 1) * w + j] >= table[i * w + j + 1]) {
      out.add(DiffLine(DiffKind.removed, a[start + i]));
      i++;
    } else {
      out.add(DiffLine(DiffKind.added, b[start + j]));
      j++;
    }
  }
  while (i < n) {
    out.add(DiffLine(DiffKind.removed, a[start + i++]));
  }
  while (j < m) {
    out.add(DiffLine(DiffKind.added, b[start + j++]));
  }
  for (var k = endA; k < a.length; k++) {
    out.add(DiffLine(DiffKind.same, a[k]));
  }
  return DiffResult(out);
}
