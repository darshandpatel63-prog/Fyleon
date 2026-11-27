// Session 18: format catalog, magic detection, Inspector facts and the pure parsers of the new viewers.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyleon/core/remote/remote_settings.dart';
import 'package:fyleon/features/formats/format_catalog.dart';
import 'package:fyleon/features/formats/format_details.dart';
import 'package:fyleon/features/formats/magic.dart';
import 'package:fyleon/features/formats/parsers/cert_parser.dart';
import 'package:fyleon/features/formats/parsers/csv_parser.dart';
import 'package:fyleon/features/formats/parsers/doc_parsers.dart';
import 'package:fyleon/features/formats/parsers/font_parser.dart';
import 'package:fyleon/features/formats/parsers/geo_parser.dart';
import 'package:fyleon/features/formats/parsers/mesh_parser.dart';
import 'package:fyleon/features/formats/parsers/mime_parser.dart';
import 'package:fyleon/features/formats/parsers/pim_parser.dart';
import 'package:fyleon/features/formats/parsers/tree_parser.dart';

Uint8List _b(List<int> x) => Uint8List.fromList(x);

const _pem = """-----BEGIN CERTIFICATE-----
MIIDfDCCAmSgAwIBAgIUIDZWvAsOpm/K+yKsvuCRRGZQdgAwDQYJKoZIhvcNAQEL
BQAwOTELMAkGA1UEBhMCSU4xFDASBgNVBAoMC0Z5bGVvbiBUZXN0MRQwEgYDVQQD
DAtmeWxlb24udGVzdDAeFw0yNjExMjcwNjA0MzBaFw0zNjExMjQwNjA0MzBaMDkx
CzAJBgNVBAYTAklOMRQwEgYDVQQKDAtGeWxlb24gVGVzdDEUMBIGA1UEAwwLZnls
ZW9uLnRlc3QwggEiMA0GCSqGSIb3DQEBAQUAA4IBDwAwggEKAoIBAQDJQ/v9FOuf
w8jSgdaOh9dbWNTd3W/tY+/Uju8oy9N7r2lpMtNff30v+kmihFndH/hs2/EvwONJ
WI/OE1ZE6ospGpjn2Zh8gEPTYyQtS/8iRYYbetxGn3on/c9FU+RmR/J74vu0+xVx
6Fzt/ifCs1wrZTLuePGU0NAWmGSuAgdFcDMhxSYEwYXrl3eEmLc3/B60qXItBGYE
LTirwrEFFjsgdSTft89fyohWlgKk8hECUZzFrwIh2SC/ejJ5UjTPDZElz2GdO1lQ
TqIgsbk49Lfrr/CqoTH3BECe0YI1MhIY08VGRByORPEllIhuaIVsAWXodAy/tvFW
iaa0DCiyylb3AgMBAAGjfDB6MB0GA1UdDgQWBBRDUVPdvlQU0r+HwBYJrYjmYutX
ejAfBgNVHSMEGDAWgBRDUVPdvlQU0r+HwBYJrYjmYutXejAPBgNVHRMBAf8EBTAD
AQH/MCcGA1UdEQQgMB6CC2Z5bGVvbi50ZXN0gg93d3cuZnlsZW9uLnRlc3QwDQYJ
KoZIhvcNAQELBQADggEBAGoiiSunvUVPAuhoQoVpTdwGUkFuowoPFY/ifPAJsQik
g24Yd1C7B3DOYkR6Sgq4XlxzGHOWoa6us+6XjqlfgLOLzzFvBiHHq2xKpiuZyzga
ZQUHj299XzarAXW0fYyZpdXCZMm/MoUQQORAjbhUyCi0ZbA2sHJdxQFaw4b6/GFB
q4ktCcXUPVaAJ181G0KieOMob/r6wh7Kr6V94UeR+f9wmVSXgs/alOi3oZLXfeB+
hqJ730uPvlJ6g5PHHU8/k1a07pyQ5w1g60HNLhz83rZrsYLLPVprjQ+nIKZAjTwR
dwKDtSp/RUOLVL60DmWu5XYbluFVIG1Wwv4cXBcup7s=
-----END CERTIFICATE-----
""";

void main() {
  group('catalog', () {
    test('lookups', () {
      expect(formatForName('photo.HEIC')?.viewer, Viewers.image);
      expect(formatForName('Dockerfile')?.viewer, Viewers.text);
      expect(formatForName('backup.tar.gz')?.viewer, Viewers.archive);
      expect(formatForName('house.dwg')?.level, ReadLevel.inspect);
      expect(formatForName('data.csv')?.viewer, Viewers.table);
      expect(formatForName('walk.gpx')?.viewer, Viewers.geo);
      expect(formatForName('nothing.zzzz'), isNull);
      expect(searchFormats('.gpx').map((f) => f.name), contains('GPS tracks & places'));
      expect(searchFormats('', category: FormatCategory.fonts).every((f) => f.category == FormatCategory.fonts), isTrue);
    });
    test('clean extensions', () {
      for (final f in formatCatalog) {
        expect(f.extensions, isNotEmpty, reason: f.name);
        for (final e in f.extensions) {
          expect(e, e.toLowerCase(), reason: e);
          expect(e.startsWith('.'), isFalse, reason: e);
        }
        expect(f.extensions.toSet().length, f.extensions.length, reason: f.name);
      }
      expect(catalogExtensionCount, greaterThan(400));
    });
  });

  group('magic', () {
    test('signatures', () {
      expect(detectMagic(_b([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0]))?.ext, 'png');
      expect(detectMagic(_b('%PDF-1.7\n'.codeUnits))?.ext, 'pdf');
      expect(detectMagic(_b([0x50, 0x4B, 0x03, 0x04, 0, 0]))?.ext, 'zip');
      expect(detectMagic(_b([...'SQLite format 3'.codeUnits, 0]))?.ext, 'sqlite');
      expect(detectMagic(_b([0, 0, 0, 0x18, ...'ftypheic'.codeUnits]))?.ext, 'heic');
      expect(detectMagic(_b([0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0]))?.ext, 'so');
      expect(detectMagic(_b('MZ'.codeUnits))?.ext, 'exe');
      expect(detectMagic(_b([]))?.label, 'Empty file');
    });
    test('text guesses', () {
      final t = detectMagic(_b(utf8.encode('hello world\nsecond line')));
      expect(t?.isText, isTrue);
      expect(t?.ext, 'txt');
      expect(detectMagic(_b(utf8.encode('{"a": 1}')))?.ext, 'json');
      expect(detectMagic(_b(utf8.encode('BEGIN:VCARD\nFN:x\nEND:VCARD')))?.ext, 'vcf');
      expect(detectMagic(_b([1, 2, 0, 3, 0xFF, 0])), isNull);
    });
    test('hex and strings', () {
      final lines = hexLines(_b(utf8.encode('Hello world, Fyleon!')));
      expect(lines.length, 2);
      expect(lines.first.startsWith('00000000  48 65 6C 6C 6F '), isTrue);
      expect(lines.first.endsWith('|Hello world, Fyl|'), isTrue);
      expect(lines[1].startsWith('00000010  '), isTrue);
      expect(extractStrings(_b([0, ...'abcdef'.codeUnits, 0, ...'xy'.codeUnits, 0, ...'12345'.codeUnits])), ['abcdef', '12345']);
    });
  });

  group('inspector facts', () {
    test('Windows PE', () {
      final b = Uint8List(0xA0);
      b[0] = 0x4D;
      b[1] = 0x5A;
      final d = ByteData.sublistView(b);
      d.setUint32(0x3C, 0x40, Endian.little);
      b.setAll(0x40, 'PE'.codeUnits);
      d.setUint16(0x44, 0x8664, Endian.little);
      d.setUint16(0x46, 3, Endian.little);
      d.setUint16(0x56, 0x0022, Endian.little);
      d.setUint16(0x58, 0x20B, Endian.little);
      d.setUint16(0x9C, 2, Endian.little);
      final f = Map.fromEntries(formatFacts(b).map((x) => MapEntry(x.$1, x.$2)));
      expect(f['Format'], 'PE32+ (64-bit)');
      expect(f['Kind'], 'Program (EXE)');
      expect(f['Processor'], 'x86-64');
      expect(f['Window type'], 'Windows app (GUI)');
    });
    test('ELF', () {
      final b = Uint8List(24);
      b.setAll(0, [0x7F, 0x45, 0x4C, 0x46, 2, 1]);
      ByteData.sublistView(b)
        ..setUint16(16, 3, Endian.little)
        ..setUint16(18, 0xB7, Endian.little);
      final f = Map.fromEntries(formatFacts(b).map((x) => MapEntry(x.$1, x.$2)));
      expect(f['Processor'], 'ARM64 (AArch64)');
      expect(f['Format'], 'ELF 64-bit, little endian');
    });
    test('torrent', () {
      final f = Map.fromEntries(formatFacts(_b('d8:announce13:http://t.test4:infod6:lengthi1024e4:name5:a.txtee'.codeUnits)).map((x) => MapEntry(x.$1, x.$2)));
      expect(f['Name'], 'a.txt');
      expect(f['Files'], '1');
      expect(f['Total size'], '1024 bytes');
      expect(f['Tracker'], 'http://t.test');
    });
    test('safetensors', () {
      final json = utf8.encode('{"w":{"dtype":"F32","shape":[2,3],"data_offsets":[0,24]},"__metadata__":{"format":"pt"}}');
      final b = Uint8List(8 + json.length + 24);
      ByteData.sublistView(b).setUint32(0, json.length, Endian.little);
      b.setAll(8, json);
      final f = Map.fromEntries(formatFacts(b).map((x) => MapEntry(x.$1, x.$2)));
      expect(f['Tensors'], '1');
      expect(f['Parameters'], '6');
      expect(f['Number types'], 'F32 x1');
      expect(f['Meta: format'], 'pt');
    });
  });

  group('csv', () {
    test('quotes, escaped quotes, CRLF', () {
      final rows = parseDelimited('a,b\n"x, y","he said ""hi"""\r\n1,2');
      expect(rows, [
        ['a', 'b'],
        ['x, y', 'he said "hi"'],
        ['1', '2'],
      ]);
    });
    test('delimiter and sorting', () {
      expect(detectDelimiter('a;b;c\n1;2;3'), ';');
      expect(detectDelimiter('x', ext: 'tsv'), '\t');
      expect(compareCells('10', '9'), greaterThan(0));
      expect(compareCells('apple', 'Banana'), lessThan(0));
    });
  });

  group('tree', () {
    test('json', () {
      final t = parseJsonTree('{"a":[1,2],"b":{"c":null}}');
      expect(t.children.length, 2);
      expect(t.children.first.summary, '[2]');
      expect(t.count, 6);
      final lines = parseJsonTree('{"a":1}\n{"a":2}');
      expect(lines.children.map((c) => c.label), ['line 1', 'line 2']);
    });
    test('xml', () {
      final t = parseXmlTree('<r x="1"><i>hi</i><i/></r>');
      expect(t.label, 'r');
      expect(t.children.map((c) => c.label), ['@x', 'i', 'i']);
      expect(t.count, 4);
      expect(searchTree(t, 'hi'), ['r/i']);
    });
  });

  group('contacts + calendar', () {
    test('vcf 3.0 and 2.1 quoted-printable', () {
      const v = 'BEGIN:VCARD\nVERSION:3.0\nFN:Darshan Patel\nN:Patel;Darshan;;;\nTEL;TYPE=CELL:+91 98765 43210\nEMAIL;TYPE=INTERNET,HOME:d@example.com\nORG:DD Tech;Labs\nEND:VCARD\n'
          'BEGIN:VCARD\nVERSION:2.1\nN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:=4D=61;Ravi;;;\nTEL;CELL:12345\nEND:VCARD\n';
      final c = parseVcf(v);
      expect(c.length, 2);
      expect(c[0].name, 'Darshan Patel');
      expect(c[0].phones.first, ('cell', '+91 98765 43210'));
      expect(c[0].emails.first, ('home', 'd@example.com'));
      expect(c[0].org, 'DD Tech - Labs');
      expect(c[0].initials, 'DP');
      expect(c[1].name, 'Ravi Ma');
      expect(c[1].phones.first.$2, '12345');
    });
    test('ics', () {
      const s = 'BEGIN:VCALENDAR\nBEGIN:VEVENT\nSUMMARY:Team meeting\nDTSTART:20261201T100000\nDTEND:20261201T110000\nLOCATION:Office\\, Room 2\nRRULE:FREQ=WEEKLY;INTERVAL=2\n'
          'BEGIN:VALARM\nSUMMARY:alarm text\nEND:VALARM\nEND:VEVENT\nBEGIN:VEVENT\nSUMMARY:Holiday\nDTSTART;VALUE=DATE:20261125\nEND:VEVENT\nEND:VCALENDAR\n';
      final e = parseIcs(s);
      expect(e.map((x) => x.summary), ['Holiday', 'Team meeting']);
      expect(e[0].allDay, isTrue);
      expect(e[1].start, DateTime(2026, 12, 1, 10));
      expect(e[1].location, 'Office, Room 2');
      expect(e[1].repeat, 'Every 2 weeks');
      expect(parseIcsDate('20261127T103000Z')!.toUtc().hour, 10);
    });
  });

  group('mail', () {
    test('multipart with encoded words, quoted-printable and an attachment', () {
      const raw = 'From: =?UTF-8?B?RGFyc2hhbg==?= <d@example.com>\nTo: a@b.c\nSubject: =?utf-8?Q?Hello_W=C3=B6rld?=\nMIME-Version: 1.0\n'
          'Content-Type: multipart/mixed; boundary="XYZ"\n\n--XYZ\nContent-Type: text/plain; charset=utf-8\nContent-Transfer-Encoding: quoted-printable\n\nHi =C3=A9t=C3=A9\n'
          '--XYZ\nContent-Type: text/plain; name="note.txt"\nContent-Disposition: attachment; filename="note.txt"\nContent-Transfer-Encoding: base64\n\naGVsbG8=\n--XYZ--\n';
      final m = parseEml(raw);
      expect(m.from, 'Darshan <d@example.com>');
      expect(m.subject, 'Hello Wörld');
      expect(m.text!.trim(), 'Hi été');
      expect(m.attachments.length, 1);
      expect(m.attachments.first.name, 'note.txt');
      expect(utf8.decode(m.attachments.first.bytes), 'hello');
    });
    test('unsafe html is cleaned', () {
      final s = safeMailHtml('<p onclick="x()">Hi<script>evil()</script><img src="https://t.co/p.png"></p>', const []);
      expect(s.contains('script'), isFalse);
      expect(s.contains('onclick'), isFalse);
      expect(s.contains('https://'), isFalse);
    });
  });

  group('gps', () {
    test('gpx track, time, climb and a place', () {
      const gpx = '<?xml version="1.0"?><gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1"><metadata><name>Walk</name></metadata><trk><name>T1</name><trkseg>'
          '<trkpt lat="23.0" lon="72.0"><ele>50</ele><time>2026-11-27T06:00:00Z</time></trkpt><trkpt lat="23.01" lon="72.0"><ele>60</ele><time>2026-11-27T06:10:00Z</time></trkpt>'
          '</trkseg></trk><wpt lat="23.005" lon="72.001"><name>Tea</name></wpt></gpx>';
      final g = parseGpx(gpx);
      expect(g.name, 'Walk');
      expect(g.tracks.single.name, 'T1');
      expect(g.tracks.single.lengthMeters, closeTo(1112, 2));
      expect(g.tracks.single.duration, const Duration(minutes: 10));
      expect(g.tracks.single.elevation.$1, closeTo(10, 0.001));
      expect(g.places.single.name, 'Tea');
    });
    test('kml and geojson', () {
      const kml = '<kml xmlns="http://www.opengis.net/kml/2.2"><Document><name>D</name><Placemark><name>Line</name><LineString><coordinates>72.0,23.0,0 72.0,23.01,0</coordinates></LineString></Placemark>'
          '<Placemark><name>P</name><Point><coordinates>72.5,23.5</coordinates></Point></Placemark></Document></kml>';
      final k = parseKml(kml);
      expect(k.tracks.single.points.length, 2);
      expect(k.places.single.point.lat, 23.5);
      const gj = '{"type":"FeatureCollection","features":[{"type":"Feature","properties":{"name":"A"},"geometry":{"type":"Point","coordinates":[72,23]}},'
          '{"type":"Feature","properties":{},"geometry":{"type":"LineString","coordinates":[[72,23],[72,23.01]]}}]}';
      final j = parseGeoJson(gj);
      expect(j.places.single.name, 'A');
      expect(j.tracks.single.name, 'Feature 2');
      expect(formatDistance(1500), '1.50 km');
    });
  });

  group('3d', () {
    test('obj with a quad', () {
      final m = parseObj('v 0 0 0\nv 1 0 0\nv 0 1 0\nv 0 0 1\nf 1 2 3\nf 1/1/1 2/2/2 4/4/4 3\n');
      expect(m.vertexCount, 4);
      expect(m.triangleCount, 3);
      expect(m.normalized().bounds, [-1, -1, -1, 1, 1, 1]);
    });
    test('stl ascii and binary', () {
      final a = parseStl(_b(utf8.encode('solid t\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 1 0 0\nvertex 0 1 0\nendloop\nendfacet\nendsolid t\n')));
      expect(a.triangleCount, 1);
      final b = Uint8List(84 + 50);
      final d = ByteData.sublistView(b)..setUint32(80, 1, Endian.little);
      const v = [0.0, 0.0, 0.0, 2.0, 0.0, 0.0, 0.0, 3.0, 0.0];
      for (var i = 0; i < 9; i++) {
        d.setFloat32(84 + 12 + i * 4, v[i], Endian.little);
      }
      final m = parseStl(b);
      expect(m.triangleCount, 1);
      expect(m.vertices[3], 2.0);
      expect(m.vertices[7], 3.0);
    });
  });

  group('documents', () {
    test('rtf', () {
      final lines = parseRtf(r"{\rtf1\ansi{\fonttbl{\f0 Arial;}}\f0 Hello \b World\b0\par Caf\'e9 \u8364?\par}");
      expect(lines.where((l) => l.isNotEmpty).toList(), ['Hello World', 'Café €']);
    });
    test('flat odt + ods', () {
      const xml = '<office:document xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
          'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0"><office:body><office:text><text:h text:outline-level="2">Title</text:h>'
          '<text:p>Hello<text:s text:c="2"/>World</text:p><text:list><text:list-item><text:p>One</text:p></text:list-item></text:list>'
          '<table:table table:name="T"><table:table-row><table:table-cell><text:p>a</text:p></table:table-cell>'
          '<table:table-cell table:number-columns-repeated="2"><text:p>b</text:p></table:table-cell></table:table-row></table:table></office:text></office:body></office:document>';
      final d = parseOdt(_b(utf8.encode(xml)), 'x');
      expect(d.blocks[0].kind, BlockKind.heading);
      expect(d.blocks[0].level, 2);
      expect(d.blocks[1].text, 'Hello  World');
      expect(d.blocks[2].kind, BlockKind.listItem);
      expect(d.blocks[2].text, 'One');
      expect(d.blocks[3].rows, [
        ['a', 'b', 'b'],
      ]);
      final s = parseOds(_b(utf8.encode(xml)));
      expect(s.single.name, 'T');
      expect(s.single.rows.single, ['a', 'b', 'b']);
    });
    test('fb2', () {
      const fb = '<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink"><description><title-info><author><first-name>Ram</first-name>'
          '<last-name>Shah</last-name></author><book-title>Story</book-title></title-info></description><body><section><title><p>Chapter 1</p></title><p>Once upon a time.</p></section></body></FictionBook>';
      final d = parseFb2(fb, 'fallback');
      expect(d.title, 'Story');
      expect(d.author, 'Ram Shah');
      expect(d.blocks.first.kind, BlockKind.heading);
      expect(d.blocks.first.text, 'Chapter 1');
      expect(d.blocks[1].text, 'Once upon a time.');
      expect(d.words, 6);
    });
    test('jupyter', () {
      const nb = '{"metadata":{"language_info":{"name":"python"}},"cells":[{"cell_type":"markdown","source":["# Hi\\n","text"]},'
          '{"cell_type":"code","execution_count":3,"source":"print(1)","outputs":[{"output_type":"stream","text":["1\\n"]},'
          '{"output_type":"error","ename":"E","evalue":"bad","traceback":["\\u001b[31mline\\u001b[0m"]}]}]}';
      final n = parseNotebook(nb);
      expect(n.language, 'python');
      expect(n.cells.length, 2);
      expect(n.cells[0].source, '# Hi\ntext');
      expect(n.cells[1].count, 3);
      expect(n.cells[1].outputs[0].text, '1\n');
      expect(n.cells[1].outputs[1].isError, isTrue);
      expect(n.cells[1].outputs[1].text, 'E: bad\nline');
    });
  });

  group('fonts + certificates', () {
    test('font name table', () {
      final name = <int>[0, 0, 0, 1, 0, 18, 0, 3, 0, 1, 0x04, 0x09, 0, 1, 0, 8, 0, 0, 0, 0x54, 0, 0x65, 0, 0x73, 0, 0x74];
      final maxp = <int>[0, 0, 0x50, 0, 0x01, 0x2C];
      final b = BytesBuilder()
        ..add([0, 1, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0])
        ..add([...'maxp'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 44, 0, 0, 0, 6])
        ..add([...'name'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 50, 0, 0, 0, name.length])
        ..add(maxp)
        ..add(name);
      final f = parseFont(b.toBytes());
      expect(f.glyphs, 300);
      expect(f.family, 'Test');
      expect(f.tables, ['maxp', 'name']);
    });
    test('x509 certificate (openssl self-signed)', () {
      final list = parseCertFile(_b(utf8.encode(_pem)));
      expect(list.length, 1);
      final c = list.single;
      expect(c.subject, 'C=IN, O=Fyleon Test, CN=fyleon.test');
      expect(c.selfSigned, isTrue);
      expect(c.version, 3);
      expect(c.keyType, 'RSA');
      expect(c.keyBits, 2048);
      expect(c.signature, 'SHA-256 with RSA');
      expect(c.altNames, ['fyleon.test', 'www.fyleon.test']);
      expect(c.isCa, isTrue);
      expect(c.notBefore, DateTime.utc(2026, 11, 27, 6, 4, 30));
      expect(c.notAfter, DateTime.utc(2036, 11, 24, 6, 4, 30));
      expect(c.sha256Fp.startsWith('51:FB:42:F2:E5:B8:09:B6'), isTrue);
    });
    test('private keys are never decoded', () {
      final list = parseCertFile(_b(utf8.encode('-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n')));
      expect(list.single.kind.contains('not shown'), isTrue);
      expect(list.single.subject, '');
    });
  });

  test('viewer banner remote key', () {
    expect(const RemoteSettings().viewerBannerEnabled, isTrue);
    expect(RemoteSettings.fromJson({'ads': {'viewerBanner': false}}).viewerBannerEnabled, isFalse);
  });
}
