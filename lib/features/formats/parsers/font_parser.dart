import 'dart:convert';
import 'dart:typed_data';

// TrueType / OpenType: the 'name' table (family, style, version, designer, licence...) and glyph count. Pure, tested.

class FontInfo {
  final Map<int, String> names = {};
  int glyphs = 0;
  List<String> tables = [];

  String get family => names[16] ?? names[1] ?? 'Unknown font';
  String get style => names[17] ?? names[2] ?? '';
  String get fullName => names[4] ?? '$family $style'.trim();
  String? get version => names[5];
  String? get copyright => names[0];
  String? get designer => names[9];
  String? get vendor => names[8];
  String? get license => names[13];
  String? get licenseUrl => names[14];
  String? get description => names[10];
}

/// Name ids of the OpenType spec.
const fontNameLabels = {
  0: 'Copyright',
  1: 'Family',
  2: 'Style',
  4: 'Full name',
  5: 'Version',
  6: 'PostScript name',
  7: 'Trademark',
  8: 'Maker',
  9: 'Designer',
  10: 'Description',
  11: 'Vendor web site',
  12: 'Designer web site',
  13: 'Licence',
  14: 'Licence web site',
  16: 'Typographic family',
  17: 'Typographic style',
  19: 'Sample text',
};

FontInfo parseFont(Uint8List b) {
  final d = ByteData.sublistView(b);
  final info = FontInfo();
  if (b.length < 12) throw const FormatException('Not a font');
  final numTables = d.getUint16(4);
  final tables = <String, (int, int)>{};
  for (var i = 0; i < numTables; i++) {
    final o = 12 + i * 16;
    if (o + 16 > b.length) break;
    final tag = latin1.decode(b.sublist(o, o + 4));
    tables[tag] = (d.getUint32(o + 8), d.getUint32(o + 12));
  }
  info.tables = tables.keys.toList()..sort();
  final maxp = tables['maxp'];
  if (maxp != null && maxp.$1 + 6 <= b.length) info.glyphs = d.getUint16(maxp.$1 + 4);
  final name = tables['name'];
  if (name == null) return info;
  final base = name.$1;
  final count = d.getUint16(base + 2);
  final strings = base + d.getUint16(base + 4);
  // prefer Windows Unicode English, then any Windows, then Mac Roman
  final chosen = <int, (int, String)>{}; // nameId -> (rank, text)
  for (var i = 0; i < count; i++) {
    final r = base + 6 + i * 12;
    if (r + 12 > b.length) break;
    final platform = d.getUint16(r);
    final encoding = d.getUint16(r + 2);
    final lang = d.getUint16(r + 4);
    final id = d.getUint16(r + 6);
    final len = d.getUint16(r + 8);
    final off = strings + d.getUint16(r + 10);
    if (off + len > b.length) continue;
    String text;
    int rank;
    if (platform == 3 || platform == 0) {
      final units = <int>[];
      for (var k = 0; k + 1 < len; k += 2) {
        units.add(d.getUint16(off + k));
      }
      text = String.fromCharCodes(units);
      rank = (platform == 3 && (lang == 0x409)) ? 0 : 1;
    } else if (platform == 1 && encoding == 0) {
      text = latin1.decode(b.sublist(off, off + len));
      rank = 2;
    } else {
      continue;
    }
    final prev = chosen[id];
    if (prev == null || rank < prev.$1) chosen[id] = (rank, text.trim());
  }
  chosen.forEach((k, v) => info.names[k] = v.$2);
  return info;
}
