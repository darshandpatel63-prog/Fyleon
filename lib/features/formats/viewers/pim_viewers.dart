import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../files/domain/file_item.dart';
import '../format_scaffold.dart';
import '../parsers/pim_parser.dart';

String _readText(List<int> bytes) {
  final t = utf8.decode(bytes, allowMalformed: true);
  return t.contains('�') ? latin1.decode(bytes) : t;
}

Future<List<Contact>> _contacts(String path) async => parseVcf(_readText(await File(path).readAsBytes()));

Future<List<CalEvent>> _events(String path) async => parseIcs(_readText(await File(path).readAsBytes()));

void _copy(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Copied: $text'), duration: const Duration(seconds: 1)));
}

/// Contacts (.vcf): searchable list, tap = all details (numbers, mails, addresses...). Long-press a value = copy.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key, required this.item});

  final FileItem item;

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return FormatScaffold(
      item: widget.item,
      body: FormatLoader<List<Contact>>(
        load: () => compute(_contacts, widget.item.path),
        builder: (context, all) {
          if (all.isEmpty) return const FormatMessage(icon: Icons.contacts_outlined, text: 'No contacts found in this file.');
          final q = _q.toLowerCase();
          final list = q.isEmpty
              ? all
              : all.where((c) => c.name.toLowerCase().contains(q) || c.phones.any((p) => p.$2.contains(q)) || c.emails.any((e) => e.$2.toLowerCase().contains(q))).toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: TextField(
                  decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search_rounded), hintText: 'Search ${all.length} contacts', border: const OutlineInputBorder()),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final c = list[i];
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundImage: c.photo == null ? null : MemoryImage(c.photo!),
                        child: c.photo == null ? Text(c.initials) : null,
                      ),
                      title: Text(c.name),
                      subtitle: Text([if (c.phones.isNotEmpty) c.phones.first.$2, if (c.org != null) c.org!].join('  -  '), maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () => _details(context, c),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _details(BuildContext context, Contact c) {
    Widget line(IconData icon, String label, String value) => ListTile(
          leading: Icon(icon),
          title: Text(value),
          subtitle: label.isEmpty ? null : Text(label),
          onLongPress: () => _copy(context, value),
          trailing: IconButton(icon: const Icon(Icons.copy_rounded), onPressed: () => _copy(context, value)),
        );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
          child: ListView(
            shrinkWrap: true,
            children: [
              Center(
                child: CircleAvatar(
                  radius: 40,
                  backgroundImage: c.photo == null ? null : MemoryImage(c.photo!),
                  child: c.photo == null ? Text(c.initials, style: const TextStyle(fontSize: 26)) : null,
                ),
              ),
              Padding(padding: const EdgeInsets.all(12), child: Text(c.name, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
              if (c.org != null || c.title != null) Text([c.title, c.org].whereType<String>().join(', '), textAlign: TextAlign.center),
              for (final p in c.phones) line(Icons.phone_rounded, p.$1, p.$2),
              for (final e in c.emails) line(Icons.email_rounded, e.$1, e.$2),
              for (final a in c.addresses) line(Icons.place_rounded, a.$1, a.$2),
              for (final u in c.urls) line(Icons.link_rounded, '', u),
              if (c.birthday != null) line(Icons.cake_rounded, 'Birthday', c.birthday!),
              if (c.note != null) line(Icons.notes_rounded, 'Note', c.note!),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// Calendar (.ics): events grouped by day, upcoming first marked.
class CalendarScreen extends StatelessWidget {
  const CalendarScreen({super.key, required this.item});

  final FileItem item;

  String _day(DateTime d) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    const w = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${w[d.weekday - 1]}, ${d.day} ${m[d.month - 1]} ${d.year}';
  }

  String _time(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FormatScaffold(
      item: item,
      body: FormatLoader<List<CalEvent>>(
        load: () => compute(_events, item.path),
        builder: (context, events) {
          if (events.isEmpty) return const FormatMessage(icon: Icons.event_busy_rounded, text: 'No events found in this file.');
          final now = DateTime.now();
          final rows = <Widget>[];
          String? lastDay;
          for (final e in events) {
            final d = e.start;
            final day = d == null ? 'No date' : _day(d);
            if (day != lastDay) {
              rows.add(Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(day, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800)),
              ));
              lastDay = day;
            }
            final past = e.end != null ? e.end!.isBefore(now) : (d != null && d.isBefore(now));
            rows.add(ListTile(
              leading: Icon(Icons.event_rounded, color: past ? scheme.onSurfaceVariant : scheme.primary),
              title: Text(e.summary, style: TextStyle(color: past ? scheme.onSurfaceVariant : null)),
              subtitle: Text([
                if (e.allDay) 'All day' else if (d != null) '${_time(d)}${e.end != null ? ' - ${_time(e.end!)}' : ''}',
                if (e.location != null && e.location!.isNotEmpty) e.location!,
                if (e.repeat != null) e.repeat!,
              ].join('  -  ')),
              onTap: e.description == null && e.organizer == null
                  ? null
                  : () => showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(e.summary),
                          content: SingleChildScrollView(
                            child: SelectableText([if (e.organizer != null) 'Organizer: ${e.organizer}', if (e.description != null) e.description!].join('\n\n')),
                          ),
                          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
                        ),
                      ),
            ));
          }
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text('${events.length} events', style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
              ),
              ...rows,
            ],
          );
        },
      ),
    );
  }
}
