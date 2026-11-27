import 'dart:convert';
import 'dart:typed_data';

// Extra facts the Inspector shows for some binary formats (blueprint R1 "Inspect"). Pure Dart, bounded, tested.
// Nothing here executes or unpacks anything; it only reads headers.

typedef Fact = (String, String);

int _u16le(Uint8List b, int o) => b[o] | (b[o + 1] << 8);
int _u32le(Uint8List b, int o) => b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
int _u16be(Uint8List b, int o) => (b[o] << 8) | b[o + 1];
int _u32be(Uint8List b, int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
int _u64le(Uint8List b, int o) => _u32le(b, o) + _u32le(b, o + 4) * 4294967296;

/// Facts for the file head [h] (the Inspector reads up to 1 MB for these).
List<Fact> formatFacts(Uint8List h) {
  try {
    if (h.length >= 64 && h[0] == 0x4D && h[1] == 0x5A) return peFacts(h);
    if (h.length >= 20 && h[0] == 0x7F && h[1] == 0x45 && h[2] == 0x4C && h[3] == 0x46) return elfFacts(h);
    if (h.length >= 8 && h[0] == 0xCA && h[1] == 0xFE && h[2] == 0xBA && h[3] == 0xBE && h[7] >= 45) return classFacts(h);
    if (h.length >= 8 && String.fromCharCodes(h.sublist(0, 4)) == 'GGUF') return ggufFacts(h);
    if (h.length >= 100 && String.fromCharCodes(h.sublist(0, 15)) == 'SQLite format 3') return sqliteFacts(h);
    if (h.length >= 8 && h[0] == 0 && h[1] == 0x61 && h[2] == 0x73 && h[3] == 0x6D) return [('WebAssembly version', '${_u32le(h, 4)}')];
    if (h.isNotEmpty && h[0] == 0x64 /* d */) {
      final t = torrentFacts(h);
      if (t.isNotEmpty) return t;
    }
    final st = safetensorsFacts(h);
    if (st.isNotEmpty) return st;
  } catch (_) {}
  return const [];
}

// ------------------------------------------------------------------ Windows PE

List<Fact> peFacts(Uint8List h) {
  final pe = _u32le(h, 0x3C);
  if (pe <= 0 || pe + 24 > h.length || h[pe] != 0x50 || h[pe + 1] != 0x45) return [('Format', 'MS-DOS program (no PE header)')];
  final machine = _u16le(h, pe + 4);
  final sections = _u16le(h, pe + 6);
  final chars = _u16le(h, pe + 22);
  final opt = pe + 24;
  final magic = opt + 2 <= h.length ? _u16le(h, opt) : 0;
  final subsystemOff = opt + 68;
  final subsystem = subsystemOff + 2 <= h.length ? _u16le(h, subsystemOff) : 0;
  final cpu = switch (machine) {
    0x14C => 'x86 (32-bit)',
    0x8664 => 'x86-64',
    0x1C0 || 0x1C4 => 'ARM',
    0xAA64 => 'ARM64',
    _ => '0x${machine.toRadixString(16)}',
  };
  return [
    ('Format', magic == 0x20B ? 'PE32+ (64-bit)' : 'PE32'),
    ('Kind', (chars & 0x2000) != 0 ? 'Library (DLL)' : 'Program (EXE)'),
    ('Processor', cpu),
    ('Sections', '$sections'),
    ('Window type', switch (subsystem) { 2 => 'Windows app (GUI)', 3 => 'Console', 1 => 'Driver / native', 10 || 11 || 12 => 'EFI', _ => '$subsystem' }),
    ('Note', 'Windows programs cannot run on Android. Fyleon never runs files.'),
  ];
}

// ------------------------------------------------------------------ ELF

List<Fact> elfFacts(Uint8List h) {
  final is64 = h[4] == 2;
  final le = h[5] == 1;
  final type = le ? _u16le(h, 16) : _u16be(h, 16);
  final machine = le ? _u16le(h, 18) : _u16be(h, 18);
  return [
    ('Format', 'ELF ${is64 ? '64-bit' : '32-bit'}, ${le ? 'little' : 'big'} endian'),
    ('Kind', switch (type) { 1 => 'Object file', 2 => 'Program', 3 => 'Shared library / program (PIE)', 4 => 'Core dump', _ => '$type' }),
    ('Processor', switch (machine) { 3 => 'x86', 0x3E => 'x86-64', 0x28 => 'ARM (32-bit)', 0xB7 => 'ARM64 (AArch64)', 0xF3 => 'RISC-V', 8 => 'MIPS', _ => '0x${machine.toRadixString(16)}' }),
  ];
}

// ------------------------------------------------------------------ Java class

List<Fact> classFacts(Uint8List h) {
  final major = _u16be(h, 6);
  final java = major >= 45 ? (major <= 48 ? '1.${major - 44}' : '${major - 44}') : '?';
  return [('Format', 'Java class file'), ('Made for', 'Java $java (class version $major)')];
}

// ------------------------------------------------------------------ SQLite

List<Fact> sqliteFacts(Uint8List h) {
  var page = _u16be(h, 16);
  if (page == 1) page = 65536;
  final pages = _u32be(h, 28);
  return [
    ('Format', 'SQLite 3 database'),
    ('Page size', '$page bytes'),
    ('Pages', '$pages'),
    ('Schema version', '${_u32be(h, 40)}'),
    ('Text encoding', switch (_u32be(h, 56)) { 2 => 'UTF-16le', 3 => 'UTF-16be', _ => 'UTF-8' }),
  ];
}

// ------------------------------------------------------------------ Safetensors (8-byte length + JSON header)

List<Fact> safetensorsFacts(Uint8List h) {
  if (h.length < 10) return const [];
  final len = _u64le(h, 0);
  if (len <= 2 || len > 100 * 1024 * 1024 || h[8] != 0x7B /* { */) return const [];
  if (8 + len > h.length) return [('Format', 'Safetensors AI model'), ('Header', '${(len / 1024).toStringAsFixed(0)} KB (too big to read here)')];
  final j = jsonDecode(utf8.decode(h.sublist(8, 8 + len)));
  if (j is! Map) return const [];
  final dtypes = <String, int>{};
  var params = 0;
  var tensors = 0;
  Map? meta;
  j.forEach((k, v) {
    if (k == '__metadata__') {
      if (v is Map) meta = v;
      return;
    }
    if (v is Map) {
      tensors++;
      final d = '${v['dtype']}';
      dtypes[d] = (dtypes[d] ?? 0) + 1;
      final shape = v['shape'];
      if (shape is List) params += shape.fold<int>(1, (a, b) => a * (b is int ? b : 1));
    }
  });
  return [
    ('Format', 'Safetensors AI model'),
    ('Tensors', '$tensors'),
    ('Parameters', humanCount(params)),
    ('Number types', dtypes.entries.map((e) => '${e.key} x${e.value}').join(', ')),
    if (meta != null) for (final e in meta!.entries.take(8)) ('Meta: ${e.key}', '${e.value}'),
  ];
}

String humanCount(int n) {
  if (n >= 1000000000) return '${(n / 1e9).toStringAsFixed(2)} billion';
  if (n >= 1000000) return '${(n / 1e6).toStringAsFixed(1)} million';
  if (n >= 1000) return '${(n / 1e3).toStringAsFixed(1)} thousand';
  return '$n';
}

// ------------------------------------------------------------------ GGUF (llama.cpp models)

List<Fact> ggufFacts(Uint8List h) {
  final version = _u32le(h, 4);
  if (h.length < 24) return [('Format', 'GGUF AI model'), ('Version', '$version')];
  final tensors = _u64le(h, 8);
  final kvs = _u64le(h, 16);
  final facts = <Fact>[('Format', 'GGUF AI model (llama.cpp)'), ('Version', '$version'), ('Tensors', '$tensors')];
  var o = 24;
  String readStr() {
    final n = _u64le(h, o);
    o += 8;
    if (n > 65536 || o + n > h.length) throw const FormatException('long');
    final s = utf8.decode(h.sublist(o, o + n), allowMalformed: true);
    o += n;
    return s;
  }

  // scalar sizes per value type id
  const sizes = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8};
  const wanted = {'general.architecture', 'general.name', 'general.size_label', 'general.file_type', 'general.quantization_version', 'general.license'};
  try {
    for (var i = 0; i < kvs && i < 4000 && o < h.length; i++) {
      final key = readStr();
      final type = _u32le(h, o);
      o += 4;
      String? value;
      if (type == 8) {
        value = readStr();
      } else if (type == 9) {
        final at = _u32le(h, o);
        final count = _u64le(h, o + 4);
        o += 12;
        if (at == 8) {
          for (var k = 0; k < count; k++) {
            final n = _u64le(h, o);
            o += 8 + n;
            if (o > h.length) throw const FormatException('end');
          }
        } else {
          final sz = sizes[at];
          if (sz == null) break;
          o += sz * count;
        }
        value = '$count values';
      } else {
        final sz = sizes[type];
        if (sz == null) break;
        if (type == 4) value = '${_u32le(h, o)}';
        if (type == 7) value = h[o] != 0 ? 'true' : 'false';
        o += sz;
      }
      if (wanted.contains(key) && value != null) facts.add((key.replaceFirst('general.', ''), value));
      if (key.endsWith('.context_length') && type == 4) facts.add(('context length', '${_u32le(h, o - 4)}'));
    }
  } catch (_) {}
  return facts;
}

// ------------------------------------------------------------------ BitTorrent (bencode)

/// Tiny bencode reader. Returns (value, next offset). Throws on bad input.
(Object, int) bdecode(Uint8List b, int o, [int depth = 0]) {
  if (depth > 32 || o >= b.length) throw const FormatException('bencode');
  final c = b[o];
  if (c == 0x69 /* i */) {
    final end = b.indexOf(0x65, o);
    return (int.parse(String.fromCharCodes(b.sublist(o + 1, end))), end + 1);
  }
  if (c == 0x6C /* l */) {
    final list = <Object>[];
    var p = o + 1;
    while (b[p] != 0x65) {
      final (v, n) = bdecode(b, p, depth + 1);
      list.add(v);
      p = n;
    }
    return (list, p + 1);
  }
  if (c == 0x64 /* d */) {
    final map = <String, Object>{};
    var p = o + 1;
    while (b[p] != 0x65) {
      final (k, n) = bdecode(b, p, depth + 1);
      final (v, n2) = bdecode(b, n, depth + 1);
      map[k is Uint8List ? latin1.decode(k) : '$k'] = v;
      p = n2;
    }
    return (map, p + 1);
  }
  if (c >= 0x30 && c <= 0x39) {
    final colon = b.indexOf(0x3A, o);
    final len = int.parse(String.fromCharCodes(b.sublist(o, colon)));
    final start = colon + 1;
    if (start + len > b.length) throw const FormatException('short');
    return (Uint8List.sublistView(b, start, start + len), start + len);
  }
  throw const FormatException('bencode');
}

String _bstr(Object? v) => v is Uint8List ? utf8.decode(v, allowMalformed: true) : '${v ?? ''}';

List<Fact> torrentFacts(Uint8List h) {
  try {
    final (root, _) = bdecode(h, 0);
    if (root is! Map<String, Object>) return const [];
    final info = root['info'];
    if (info is! Map<String, Object>) return const [];
    final files = info['files'];
    var total = 0;
    var count = 1;
    if (files is List) {
      count = files.length;
      for (final f in files) {
        if (f is Map && f['length'] is int) total += f['length'] as int;
      }
    } else if (info['length'] is int) {
      total = info['length'] as int;
    }
    return [
      ('Format', 'BitTorrent file'),
      ('Name', _bstr(info['name'])),
      ('Files', '$count'),
      ('Total size', '$total bytes'),
      if (root['announce'] != null) ('Tracker', _bstr(root['announce'])),
      if (root['comment'] != null) ('Comment', _bstr(root['comment'])),
    ];
  } catch (_) {
    return const [];
  }
}
