import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

// X.509 certificates and certificate requests (PEM / DER). Pure Dart DER reader, tested.
// Private keys are NEVER decoded or shown: they are only named.

class Asn1 {
  Asn1(this.tag, this.start, this.headerLen, this.length, this.bytes);

  final int tag;
  final int start; // offset of the tag byte
  final int headerLen;
  final int length;
  final Uint8List bytes; // the whole document

  int get valueStart => start + headerLen;
  int get end => valueStart + length;
  bool get constructed => (tag & 0x20) != 0;
  Uint8List get value => Uint8List.sublistView(bytes, valueStart, end);
  Uint8List get whole => Uint8List.sublistView(bytes, start, end);

  List<Asn1> get children {
    final out = <Asn1>[];
    var o = valueStart;
    while (o < end) {
      final c = readAsn1(bytes, o);
      out.add(c);
      o = c.end;
    }
    return out;
  }
}

Asn1 readAsn1(Uint8List b, int o) {
  if (o + 2 > b.length) throw const FormatException('short');
  final tag = b[o];
  var len = b[o + 1];
  var hl = 2;
  if (len & 0x80 != 0) {
    final n = len & 0x7F;
    if (n == 0 || n > 4 || o + 2 + n > b.length) throw const FormatException('length');
    len = 0;
    for (var i = 0; i < n; i++) {
      len = (len << 8) | b[o + 2 + i];
    }
    hl = 2 + n;
  }
  if (o + hl + len > b.length) throw const FormatException('overflow');
  return Asn1(tag, o, hl, len, b);
}

String oidString(Uint8List v) {
  if (v.isEmpty) return '';
  final parts = <int>[v[0] ~/ 40, v[0] % 40];
  var cur = 0;
  for (var i = 1; i < v.length; i++) {
    cur = (cur << 7) | (v[i] & 0x7F);
    if (v[i] & 0x80 == 0) {
      parts.add(cur);
      cur = 0;
    }
  }
  return parts.join('.');
}

const _oidNames = {
  '2.5.4.3': 'CN',
  '2.5.4.6': 'C',
  '2.5.4.7': 'L',
  '2.5.4.8': 'ST',
  '2.5.4.10': 'O',
  '2.5.4.11': 'OU',
  '2.5.4.5': 'serialNumber',
  '1.2.840.113549.1.9.1': 'E',
  '1.2.840.113549.1.1.1': 'RSA',
  '1.2.840.113549.1.1.5': 'SHA-1 with RSA',
  '1.2.840.113549.1.1.11': 'SHA-256 with RSA',
  '1.2.840.113549.1.1.12': 'SHA-384 with RSA',
  '1.2.840.113549.1.1.13': 'SHA-512 with RSA',
  '1.2.840.10045.2.1': 'EC',
  '1.2.840.10045.4.3.2': 'ECDSA with SHA-256',
  '1.2.840.10045.4.3.3': 'ECDSA with SHA-384',
  '1.3.101.112': 'Ed25519',
  '1.2.840.10045.3.1.7': 'P-256',
  '1.3.132.0.34': 'P-384',
};

String oidName(String oid) => _oidNames[oid] ?? oid;

String _str(Asn1 a) {
  if (a.tag == 0x1E) {
    // BMPString (UTF-16BE)
    final v = a.value;
    return String.fromCharCodes([for (var i = 0; i + 1 < v.length; i += 2) (v[i] << 8) | v[i + 1]]);
  }
  return utf8.decode(a.value, allowMalformed: true);
}

/// "CN=example.com, O=Example, C=US"
String nameToString(Asn1 name) {
  final parts = <String>[];
  for (final set in name.children) {
    for (final atv in set.children) {
      final k = atv.children;
      if (k.length < 2) continue;
      parts.add('${oidName(oidString(k[0].value))}=${_str(k[1])}');
    }
  }
  return parts.join(', ');
}

DateTime? _time(Asn1 t) {
  final s = latin1.decode(t.value);
  // UTCTime (tag 0x17) has a 2-digit year, GeneralizedTime (0x18) a 4-digit one
  final yearDigits = t.tag == 0x17 ? 2 : 4;
  final m = RegExp('^(\\d{$yearDigits})(\\d{2})(\\d{2})(\\d{2})(\\d{2})(\\d{2})?Z\$').firstMatch(s);
  if (m == null) return null;
  var y = int.parse(m[1]!);
  if (m[1]!.length == 2) y += y < 50 ? 2000 : 1900;
  return DateTime.utc(y, int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6] ?? '0'));
}

class CertInfo {
  String kind = 'Certificate';
  String subject = '';
  String issuer = '';
  String serial = '';
  int version = 1;
  DateTime? notBefore;
  DateTime? notAfter;
  String keyType = '';
  int? keyBits;
  String signature = '';
  final List<String> altNames = [];
  bool isCa = false;
  String sha1Fp = '';
  String sha256Fp = '';

  bool get selfSigned => subject == issuer && subject.isNotEmpty;

  bool expired(DateTime now) => notAfter != null && now.isAfter(notAfter!);
}

String _fp(Digest d) => d.bytes.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(':');

/// PEM blocks ("-----BEGIN X-----") as (label, DER bytes). Plain DER input gives one ('DER', bytes).
List<(String, Uint8List)> pemBlocks(Uint8List data) {
  final text = latin1.decode(data);
  if (!text.contains('-----BEGIN ')) return [('DER', data)];
  final out = <(String, Uint8List)>[];
  for (final m in RegExp(r'-----BEGIN ([A-Z0-9 ]+)-----([\s\S]*?)-----END \1-----').allMatches(text)) {
    final label = m[1]!;
    final body = m[2]!.split('\n').where((l) => !l.contains(':')).join().replaceAll(RegExp(r'\s'), '');
    try {
      out.add((label, base64.decode(body)));
    } catch (_) {}
  }
  return out;
}

void _spki(Asn1 spki, CertInfo c) {
  final k = spki.children;
  final alg = k[0].children;
  c.keyType = oidName(oidString(alg[0].value));
  if (alg.length > 1 && alg[1].tag == 0x06) c.keyType += ' ${oidName(oidString(alg[1].value))}';
  if (c.keyType.startsWith('RSA') && k.length > 1) {
    try {
      final bits = k[1].value; // BIT STRING: first byte = unused bits
      final rsa = readAsn1(Uint8List.fromList(bits.sublist(1)), 0);
      final mod = rsa.children[0].value;
      final lead = mod.isNotEmpty && mod[0] == 0 ? 1 : 0;
      c.keyBits = (mod.length - lead) * 8;
    } catch (_) {}
  }
}

CertInfo parseCertificate(Uint8List der) {
  final c = CertInfo();
  c.sha1Fp = _fp(sha1.convert(der));
  c.sha256Fp = _fp(sha256.convert(der));
  final top = readAsn1(der, 0).children;
  final tbs = top[0].children;
  var i = 0;
  if (tbs[0].tag == 0xA0) {
    c.version = tbs[0].children.first.value.last + 1;
    i = 1;
  }
  c.serial = tbs[i].value.map((b) => b.toRadixString(16).padLeft(2, '0')).join(':').toUpperCase();
  c.signature = oidName(oidString(tbs[i + 1].children.first.value));
  c.issuer = nameToString(tbs[i + 2]);
  final validity = tbs[i + 3].children;
  c.notBefore = _time(validity[0]);
  c.notAfter = _time(validity[1]);
  c.subject = nameToString(tbs[i + 4]);
  _spki(tbs[i + 5], c);
  // extensions [3]
  for (final t in tbs.skip(i + 6)) {
    if (t.tag != 0xA3) continue;
    for (final ext in t.children.first.children) {
      final e = ext.children;
      final oid = oidString(e[0].value);
      final octets = e.last.value;
      try {
        final inner = readAsn1(Uint8List.fromList(octets), 0);
        if (oid == '2.5.29.17') {
          for (final g in inner.children) {
            if (g.tag == 0x82 || g.tag == 0x81) c.altNames.add(latin1.decode(g.value));
          }
        } else if (oid == '2.5.29.19') {
          final kids = inner.children;
          c.isCa = kids.isNotEmpty && kids.first.tag == 0x01 && kids.first.value.isNotEmpty && kids.first.value.first != 0;
        }
      } catch (_) {}
    }
  }
  return c;
}

CertInfo parseCsr(Uint8List der) {
  final c = CertInfo()..kind = 'Certificate request (CSR)';
  c.sha256Fp = _fp(sha256.convert(der));
  final info = readAsn1(der, 0).children[0].children;
  c.version = info[0].value.isEmpty ? 1 : info[0].value.last + 1;
  c.subject = nameToString(info[1]);
  _spki(info[2], c);
  return c;
}

/// Everything in a .pem / .crt / .cer / .der / .csr file. Keys are listed by name only.
List<CertInfo> parseCertFile(Uint8List data) {
  final out = <CertInfo>[];
  for (final (label, der) in pemBlocks(data)) {
    if (label.contains('PRIVATE KEY')) {
      out.add(CertInfo()..kind = '$label (not shown: keep it secret)');
      continue;
    }
    try {
      if (label.contains('REQUEST')) {
        out.add(parseCsr(der));
      } else if (label.contains('CERTIFICATE') || label == 'DER') {
        out.add(parseCertificate(der));
      } else {
        out.add(CertInfo()..kind = label);
      }
    } catch (_) {
      out.add(CertInfo()..kind = '$label (could not be read)');
    }
  }
  return out;
}
