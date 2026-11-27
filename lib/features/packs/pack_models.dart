import 'dart:convert';

// Format Packs (FORMATS_BLUEPRINT.md sections 3-6): data model. Pure Dart, tested.

/// config/packs.json (written by the "Packs key" workflow): where the signed index lives + the public key.
class PacksConfig {
  const PacksConfig({this.indexUrl = '', this.publicKey = ''});

  final String indexUrl;

  /// base64 of the 32-byte Ed25519 public key.
  final String publicKey;

  bool get ready => indexUrl.startsWith('https://') && publicKey.isNotEmpty;

  factory PacksConfig.fromJson(Map<String, dynamic> j) => PacksConfig(
        indexUrl: '${j['indexUrl'] ?? ''}'.trim(),
        publicKey: '${j['publicKey'] ?? ''}'.trim(),
      );
}

/// Kinds of the blueprint. Only D (data) and W (sandboxed module) can ever be downloaded; N (native) never.
enum PackKind { data, wasm }

PackKind? packKindOf(String s) => switch (s.toUpperCase()) {
      'D' => PackKind.data,
      'W' => PackKind.wasm,
      _ => null, // 'N' and anything else are refused
    };

/// One pack of packs_index.json.
class PackEntry {
  const PackEntry({
    required this.id,
    required this.name,
    required this.category,
    required this.kind,
    required this.version,
    required this.sizeBytes,
    required this.sha256,
    required this.url,
    this.formats = const [],
    this.tags = const [],
    this.description = '',
    this.license = '',
    this.disabled = false,
  });

  final String id;
  final String name;
  final String category;
  final PackKind kind;
  final int version;
  final int sizeBytes;
  final String sha256;
  final String url;
  final List<String> formats;
  final List<String> tags;
  final String description;
  final String license;

  /// Kill switch: the owner can switch a pack off (security fix). Installed copies are then not used.
  final bool disabled;

  static final _idRe = RegExp(r'^[a-z0-9][a-z0-9-]{1,40}$');

  /// null when the entry is not safe / not valid (it is then simply not shown).
  static PackEntry? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}';
    final kind = packKindOf('${raw['kind'] ?? ''}');
    final version = raw['version'];
    final size = raw['sizeBytes'];
    final sha = '${raw['sha256'] ?? ''}'.toLowerCase();
    final url = '${raw['url'] ?? ''}';
    if (!_idRe.hasMatch(id) || kind == null || version is! int || size is! int || size <= 0) return null;
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) || !url.startsWith('https://')) return null;
    List<String> list(Object? v) => v is List ? v.map((e) => '$e'.toLowerCase()).toList() : const [];
    return PackEntry(
      id: id,
      name: '${raw['name'] ?? id}',
      category: '${raw['category'] ?? 'misc'}',
      kind: kind,
      version: version,
      sizeBytes: size,
      sha256: sha,
      url: url,
      formats: list(raw['formats']),
      tags: list(raw['tags']),
      description: '${raw['description'] ?? ''}',
      license: '${raw['license'] ?? ''}',
      disabled: raw['disabled'] == true,
    );
  }
}

class PackIndex {
  const PackIndex(this.version, this.minAppBuild, this.packs);

  final int version;
  final int minAppBuild;
  final List<PackEntry> packs;

  static PackIndex parse(List<int> bytes) {
    final j = jsonDecode(utf8.decode(bytes));
    if (j is! Map) throw const FormatException('index is not an object');
    final packs = <PackEntry>[];
    final raw = j['packs'];
    if (raw is List) {
      for (final p in raw) {
        final e = PackEntry.tryParse(p);
        if (e != null) packs.add(e);
      }
    }
    return PackIndex(j['indexVersion'] is int ? j['indexVersion'] as int : 1, j['minAppBuild'] is int ? j['minAppBuild'] as int : 0, packs);
  }
}

class InstalledPack {
  const InstalledPack(this.id, this.version, this.sha256, this.sizeBytes, this.installedAt);

  final String id;
  final int version;
  final String sha256;
  final int sizeBytes;
  final DateTime installedAt;

  Map<String, dynamic> toJson() => {'id': id, 'version': version, 'sha256': sha256, 'size': sizeBytes, 'at': installedAt.toIso8601String()};

  static InstalledPack? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['version'] is! int) return null;
    return InstalledPack(j['id'] as String, j['version'] as int, '${j['sha256'] ?? ''}', j['size'] is int ? j['size'] as int : 0,
        DateTime.tryParse('${j['at']}') ?? DateTime.fromMillisecondsSinceEpoch(0));
  }
}

enum PackStatus { available, installed, update, disabled }

PackStatus packStatus(PackEntry e, InstalledPack? i) {
  if (e.disabled) return PackStatus.disabled;
  if (i == null) return PackStatus.available;
  return e.version > i.version ? PackStatus.update : PackStatus.installed;
}

/// File types that may be inside a pack. Anything else (and ANY native / Java code) = the whole pack is refused.
const _dataExts = {'json', 'txt', 'md', 'csv', 'tsv', 'xml', 'ttf', 'otf', 'png', 'webp', 'svg', 'bin', 'dat', 'sf2', 'icc', 'traineddata', 'license'};
const _forbidden = {'so', 'dex', 'jar', 'apk', 'aab', 'class', 'exe', 'dll', 'dylib', 'sh', 'bat', 'js', 'py', 'kt', 'dart', 'odex', 'oat', 'vdex'};

/// null = OK, otherwise the reason the pack is refused. Paths must stay inside the pack folder (no "..", no absolute paths).
String? validatePackFiles(PackKind kind, List<String> names) {
  if (names.isEmpty) return 'empty pack';
  if (!names.contains('pack.json')) return 'pack.json missing';
  for (final raw in names) {
    final n = raw.replaceAll('\\', '/');
    if (n.startsWith('/') || n.split('/').contains('..') || n.contains(':')) return 'unsafe path: $raw';
    final base = n.split('/').last.toLowerCase();
    if (base.isEmpty) continue; // folder entry
    final dot = base.lastIndexOf('.');
    final ext = dot < 0 ? (base == 'license' ? 'license' : '') : base.substring(dot + 1);
    if (_forbidden.contains(ext)) return 'code files are not allowed in packs: $raw';
    if (ext == 'wasm') {
      if (kind != PackKind.wasm) return 'a data pack cannot contain a module: $raw';
      continue;
    }
    if (!_dataExts.contains(ext)) return 'file type not allowed in packs: $raw';
  }
  return null;
}

/// Size text for the page.
String packSize(int bytes) {
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '$bytes B';
}
