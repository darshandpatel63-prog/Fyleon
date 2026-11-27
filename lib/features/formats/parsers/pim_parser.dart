import 'dart:convert';
import 'dart:typed_data';

// vCard (.vcf) contacts and iCalendar (.ics) events. Pure Dart, tested.

class PimLine {
  const PimLine(this.name, this.params, this.value);

  final String name; // upper case, without group prefix ("item1.TEL" -> "TEL")
  final Map<String, String> params; // upper-case keys
  final String value;

  String? get type => params['TYPE'];
}

/// Unfolds continuation lines (start with a space or tab), also the soft line breaks of QUOTED-PRINTABLE (= at the end).
List<String> unfoldLines(String text) {
  final raw = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final out = <String>[];
  for (final l in raw) {
    if ((l.startsWith(' ') || l.startsWith('\t')) && out.isNotEmpty) {
      out[out.length - 1] = out.last + l.substring(1);
    } else if (out.isNotEmpty && out.last.endsWith('=') && out.last.toUpperCase().contains('QUOTED-PRINTABLE')) {
      out[out.length - 1] = out.last.substring(0, out.last.length - 1) + l;
    } else {
      out.add(l);
    }
  }
  return out;
}

String decodeQuotedPrintable(String s, {Encoding enc = utf8}) {
  final bytes = <int>[];
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == '=' && i + 2 < s.length) {
      final h = int.tryParse(s.substring(i + 1, i + 3), radix: 16);
      if (h != null) {
        bytes.add(h);
        i += 2;
        continue;
      }
    }
    if (c == '=' && i == s.length - 1) continue; // soft break
    bytes.addAll(utf8.encode(c));
  }
  try {
    return enc.decode(bytes);
  } catch (_) {
    return latin1.decode(bytes);
  }
}

String _unescape(String v) => v.replaceAll(r'\n', '\n').replaceAll(r'\N', '\n').replaceAll(r'\,', ',').replaceAll(r'\;', ';').replaceAll(r'\\', r'\');

PimLine? parsePimLine(String line) {
  // find the ':' that is not inside a quoted parameter
  var inQ = false;
  var colon = -1;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') inQ = !inQ;
    if (c == ':' && !inQ) {
      colon = i;
      break;
    }
  }
  if (colon <= 0) return null;
  final head = line.substring(0, colon).split(';');
  var name = head.first.toUpperCase();
  final dot = name.lastIndexOf('.');
  if (dot >= 0) name = name.substring(dot + 1);
  final params = <String, String>{};
  for (final p in head.skip(1)) {
    final eq = p.indexOf('=');
    if (eq < 0) {
      // vCard 2.1 style: TEL;CELL;HOME:...
      params['TYPE'] = params['TYPE'] == null ? p.toUpperCase() : '${params['TYPE']},${p.toUpperCase()}';
    } else {
      final k = p.substring(0, eq).toUpperCase();
      final v = p.substring(eq + 1).replaceAll('"', '');
      params[k] = params[k] == null ? v : '${params[k]},$v';
    }
  }
  var value = line.substring(colon + 1);
  if ((params['ENCODING'] ?? '').toUpperCase() == 'QUOTED-PRINTABLE') {
    final cs = (params['CHARSET'] ?? 'UTF-8').toUpperCase();
    value = decodeQuotedPrintable(value, enc: cs.contains('8859') || cs.contains('1252') ? latin1 : utf8);
  }
  return PimLine(name, params, value);
}

// ------------------------------------------------------------------ vCard

class Contact {
  String name = '';
  String? org;
  String? title;
  String? birthday;
  String? note;
  final List<(String, String)> phones = []; // (type, number)
  final List<(String, String)> emails = [];
  final List<(String, String)> addresses = [];
  final List<String> urls = [];
  Uint8List? photo;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }
}

String _typeLabel(String? t) {
  if (t == null) return '';
  final l = t.toLowerCase().split(',').where((x) => x != 'pref' && x != 'voice' && x != 'internet').toList();
  return l.isEmpty ? '' : l.first;
}

List<Contact> parseVcf(String text) {
  final out = <Contact>[];
  Contact? cur;
  String? structuredName;
  for (final raw in unfoldLines(text)) {
    final l = parsePimLine(raw);
    if (l == null) continue;
    switch (l.name) {
      case 'BEGIN':
        if (l.value.toUpperCase() == 'VCARD') {
          cur = Contact();
          structuredName = null;
        }
      case 'END':
        if (cur != null && l.value.toUpperCase() == 'VCARD') {
          if (cur.name.isEmpty && structuredName != null) cur.name = structuredName;
          if (cur.name.isEmpty) cur.name = cur.org ?? (cur.phones.isNotEmpty ? cur.phones.first.$2 : (cur.emails.isNotEmpty ? cur.emails.first.$2 : 'No name'));
          out.add(cur);
          cur = null;
        }
      default:
        final c = cur;
        if (c == null) continue;
        final v = _unescape(l.value);
        switch (l.name) {
          case 'FN':
            c.name = v.trim();
          case 'N':
            final p = l.value.split(';').map(_unescape).toList();
            final given = p.length > 1 ? p[1] : '';
            final family = p.isNotEmpty ? p[0] : '';
            structuredName = [p.length > 3 ? p[3] : '', given, p.length > 2 ? p[2] : '', family].where((x) => x.trim().isNotEmpty).join(' ');
          case 'TEL':
            c.phones.add((_typeLabel(l.type), v.trim()));
          case 'EMAIL':
            c.emails.add((_typeLabel(l.type), v.trim()));
          case 'ADR':
            final a = l.value.split(';').map(_unescape).where((x) => x.trim().isNotEmpty).join(', ');
            if (a.isNotEmpty) c.addresses.add((_typeLabel(l.type), a));
          case 'ORG':
            c.org = l.value.split(';').map(_unescape).where((x) => x.isNotEmpty).join(' - ');
          case 'TITLE':
            c.title = v;
          case 'BDAY':
            c.birthday = v;
          case 'NOTE':
            c.note = v;
          case 'URL':
            c.urls.add(v);
          case 'PHOTO':
            final enc = (l.params['ENCODING'] ?? '').toUpperCase();
            var data = l.value;
            if (data.startsWith('data:')) {
              final comma = data.indexOf(',');
              data = comma >= 0 ? data.substring(comma + 1) : '';
            } else if (!(enc == 'B' || enc == 'BASE64')) {
              continue;
            }
            try {
              c.photo = base64.decode(data.replaceAll(RegExp(r'\s'), ''));
            } catch (_) {}
        }
    }
  }
  return out;
}

// ------------------------------------------------------------------ iCalendar

class CalEvent {
  String summary = '(no title)';
  DateTime? start;
  DateTime? end;
  bool allDay = false;
  String? location;
  String? description;
  String? repeat;
  String? organizer;
}

/// 20261127, 20261127T103000, 20261127T103000Z (UTC -> local).
DateTime? parseIcsDate(String v) {
  final s = v.trim();
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?$').firstMatch(s);
  if (m == null) return null;
  final y = int.parse(m[1]!);
  final mo = int.parse(m[2]!);
  final d = int.parse(m[3]!);
  if (m[4] == null) return DateTime(y, mo, d);
  final h = int.parse(m[4]!);
  final mi = int.parse(m[5]!);
  final se = m[6] == null ? 0 : int.parse(m[6]!);
  return m[7] != null ? DateTime.utc(y, mo, d, h, mi, se).toLocal() : DateTime(y, mo, d, h, mi, se);
}

String describeRule(String rule) {
  final parts = {for (final p in rule.split(';')) if (p.contains('=')) p.split('=')[0].toUpperCase(): p.split('=')[1]};
  final f = (parts['FREQ'] ?? '').toLowerCase();
  final every = int.tryParse(parts['INTERVAL'] ?? '1') ?? 1;
  final word = switch (f) { 'daily' => 'day', 'weekly' => 'week', 'monthly' => 'month', 'yearly' => 'year', _ => f };
  return every > 1 ? 'Every $every ${word}s' : 'Every $word';
}

List<CalEvent> parseIcs(String text) {
  final out = <CalEvent>[];
  CalEvent? cur;
  var depth = 0; // ignore VALARM etc. inside an event
  for (final raw in unfoldLines(text)) {
    final l = parsePimLine(raw);
    if (l == null) continue;
    if (l.name == 'BEGIN') {
      if (l.value.toUpperCase() == 'VEVENT') {
        cur = CalEvent();
        depth = 0;
      } else if (cur != null) {
        depth++;
      }
      continue;
    }
    if (l.name == 'END') {
      if (l.value.toUpperCase() == 'VEVENT' && cur != null) {
        out.add(cur);
        cur = null;
      } else if (cur != null && depth > 0) {
        depth--;
      }
      continue;
    }
    final e = cur;
    if (e == null || depth > 0) continue;
    final v = _unescape(l.value);
    switch (l.name) {
      case 'SUMMARY':
        e.summary = v;
      case 'DTSTART':
        e.start = parseIcsDate(l.value);
        e.allDay = (l.params['VALUE'] ?? '').toUpperCase() == 'DATE' || !l.value.contains('T');
      case 'DTEND':
        e.end = parseIcsDate(l.value);
      case 'LOCATION':
        e.location = v;
      case 'DESCRIPTION':
        e.description = v;
      case 'RRULE':
        e.repeat = describeRule(l.value);
      case 'ORGANIZER':
        e.organizer = (l.params['CN'] ?? v).replaceFirst(RegExp('^mailto:', caseSensitive: false), '');
    }
  }
  out.sort((a, b) => (a.start ?? DateTime(9999)).compareTo(b.start ?? DateTime(9999)));
  return out;
}
