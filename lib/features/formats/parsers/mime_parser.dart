import 'dart:convert';
import 'dart:typed_data';

import 'pim_parser.dart' show decodeQuotedPrintable;

// E-mail (.eml, .mbox, .mht): headers, encoded words, multipart, base64 / quoted-printable, attachments. Pure, tested.

class MailAttachment {
  const MailAttachment(this.name, this.mime, this.bytes, {this.contentId});

  final String name;
  final String mime;
  final Uint8List bytes;
  final String? contentId;
}

class MailMessage {
  final Map<String, String> headers = {};
  String? text;
  String? html;
  final List<MailAttachment> attachments = [];

  String get subject => headers['subject'] ?? '(no subject)';
  String get from => headers['from'] ?? '';
  String get to => headers['to'] ?? '';
  String get cc => headers['cc'] ?? '';
  String get date => headers['date'] ?? '';
}

Encoding _charset(String? name) {
  final n = (name ?? 'utf-8').toLowerCase().replaceAll('"', '');
  if (n.contains('8859') || n.contains('1252') || n == 'us-ascii' || n.contains('latin')) return latin1;
  return utf8;
}

String _decodeBytes(List<int> b, String? charset) {
  final enc = _charset(charset);
  try {
    return enc == utf8 ? utf8.decode(b, allowMalformed: true) : enc.decode(b);
  } catch (_) {
    return latin1.decode(b);
  }
}

/// RFC 2047: =?utf-8?B?SGVsbG8=?= and =?iso-8859-1?Q?Gr=FC=DFe?= (adjacent words are joined).
String decodeEncodedWords(String s) {
  final re = RegExp(r'=\?([^?]+)\?([bBqQ])\?([^?]*)\?=');
  final joined = s.replaceAllMapped(RegExp(r'\?=\s+=\?'), (_) => '?==?');
  return joined.replaceAllMapped(re, (m) {
    final cs = m[1];
    final kind = m[2]!.toUpperCase();
    final data = m[3]!;
    try {
      if (kind == 'B') return _decodeBytes(base64.decode(_padB64(data)), cs);
      final bytes = latin1.encode(decodeQuotedPrintable(data.replaceAll('_', ' '), enc: latin1));
      return _decodeBytes(bytes, cs);
    } catch (_) {
      return m[0]!;
    }
  });
}

String _padB64(String s) {
  final t = s.replaceAll(RegExp(r'[^A-Za-z0-9+/=]'), '');
  final r = t.length % 4;
  return r == 0 ? t : t + '=' * (4 - r);
}

/// Splits "a; b=c; d=\"e f\"" into the first value + lower-case parameters.
(String, Map<String, String>) parseHeaderValue(String v) {
  final parts = <String>[];
  final cur = StringBuffer();
  var inQ = false;
  for (var i = 0; i < v.length; i++) {
    final c = v[i];
    if (c == '"') inQ = !inQ;
    if (c == ';' && !inQ) {
      parts.add(cur.toString());
      cur.clear();
    } else {
      cur.write(c);
    }
  }
  parts.add(cur.toString());
  final params = <String, String>{};
  for (final p in parts.skip(1)) {
    final eq = p.indexOf('=');
    if (eq > 0) params[p.substring(0, eq).trim().toLowerCase().replaceAll('*', '')] = p.substring(eq + 1).trim().replaceAll('"', '');
  }
  return (parts.first.trim().toLowerCase(), params);
}

/// Headers (unfolded, lower-case names) and the body offset.
(Map<String, String>, String) _splitHead(String raw) {
  final norm = raw.replaceAll('\r\n', '\n');
  final idx = norm.indexOf('\n\n');
  final headText = idx < 0 ? norm : norm.substring(0, idx);
  final body = idx < 0 ? '' : norm.substring(idx + 2);
  final headers = <String, String>{};
  String? last;
  for (final l in headText.split('\n')) {
    if ((l.startsWith(' ') || l.startsWith('\t')) && last != null) {
      headers[last] = '${headers[last]} ${l.trim()}';
      continue;
    }
    final c = l.indexOf(':');
    if (c <= 0) continue;
    last = l.substring(0, c).trim().toLowerCase();
    final v = l.substring(c + 1).trim();
    headers[last] = headers.containsKey(last) && last == 'received' ? headers[last]! : v;
  }
  return (headers, body);
}

List<int> _transferDecode(String body, String? encoding) {
  final e = (encoding ?? '').toLowerCase().trim();
  if (e == 'base64') {
    try {
      return base64.decode(_padB64(body));
    } catch (_) {
      return latin1.encode(body);
    }
  }
  if (e == 'quoted-printable') {
    return latin1.encode(decodeQuotedPrintable(body.replaceAll('=\n', ''), enc: latin1));
  }
  return latin1.encode(body);
}

void _walk(String raw, MailMessage msg, {int depth = 0, bool top = false}) {
  if (depth > 12) return;
  final (h, body) = _splitHead(raw);
  if (top) {
    h.forEach((k, v) => msg.headers[k] = decodeEncodedWords(v));
  }
  final (type, params) = parseHeaderValue(h['content-type'] ?? 'text/plain; charset=us-ascii');
  final (disp, dparams) = parseHeaderValue(h['content-disposition'] ?? '');
  if (type.startsWith('multipart/')) {
    final b = params['boundary'];
    if (b == null) return;
    final parts = body.split('--$b');
    for (final p in parts.skip(1)) {
      if (p.startsWith('--')) break; // closing boundary
      _walk(p.startsWith('\n') ? p.substring(1) : p, msg, depth: depth + 1);
    }
    return;
  }
  if (type == 'message/rfc822' && disp != 'attachment') {
    _walk(body, msg, depth: depth + 1);
    return;
  }
  final bytes = _transferDecode(body, h['content-transfer-encoding']);
  final name = decodeEncodedWords(dparams['filename'] ?? params['name'] ?? '');
  final isAttachment = disp == 'attachment' || (name.isNotEmpty && !type.startsWith('text/'));
  if (!isAttachment && type == 'text/plain' && msg.text == null) {
    msg.text = _decodeBytes(bytes, params['charset']);
  } else if (!isAttachment && type == 'text/html' && msg.html == null) {
    msg.html = _decodeBytes(bytes, params['charset']);
  } else {
    final cid = h['content-id']?.replaceAll(RegExp('[<>]'), '');
    msg.attachments.add(MailAttachment(name.isEmpty ? 'part${msg.attachments.length + 1}.${type.split('/').last}' : name, type, Uint8List.fromList(bytes), contentId: cid));
  }
}

/// One message (.eml / .mht). Input is read as latin1 so every byte survives until the charset is known.
MailMessage parseEml(String latin1Text) {
  final m = MailMessage();
  _walk(latin1Text, m, top: true);
  return m;
}

/// Mailbox file: messages start with a line "From " at the beginning of a line.
List<MailMessage> parseMbox(String latin1Text, {int max = 2000}) {
  final norm = latin1Text.replaceAll('\r\n', '\n');
  final chunks = norm.split(RegExp(r'^From .*$', multiLine: true));
  final out = <MailMessage>[];
  for (final c in chunks) {
    final t = c.trimLeft();
    if (t.isEmpty) continue;
    out.add(parseEml(t.replaceAll(RegExp(r'^>From ', multiLine: true), 'From ')));
    if (out.length >= max) break;
  }
  return out;
}

/// HTML mail made safe for display: scripts / iframes / forms removed, remote pictures blocked
/// (remote pictures tell the sender you read the mail), cid: pictures replaced by data: URIs.
String safeMailHtml(String html, List<MailAttachment> atts, {bool allowRemote = false}) {
  var s = html
      .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<(iframe|object|embed|form)[\s\S]*?(</\1>|/>)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\son\w+\s*=\s*("[^"]*"|' "'[^']*'" r')', caseSensitive: false), '');
  for (final a in atts) {
    if (a.contentId != null && a.mime.startsWith('image/')) {
      s = s.replaceAll('cid:${a.contentId}', 'data:${a.mime};base64,${base64.encode(a.bytes)}');
    }
  }
  if (!allowRemote) {
    s = s.replaceAllMapped(RegExp(r'''(src|background)\s*=\s*(["']?)https?://''', caseSensitive: false), (m) => '${m[1]}=${m[2]}about:blank#');
  }
  return s;
}
