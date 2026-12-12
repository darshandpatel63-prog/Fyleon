import 'github_api.dart';
import 'github_http.dart';
import 'github_repos.dart';

/// CS10: releases and their files (assets), tags, and read-only deployment / environment information.
/// Needs the app permissions Contents (releases, assets, tags), Deployments (read), Environments (read).

class AssetInfo {
  const AssetInfo({required this.id, required this.name, required this.size, required this.downloads});

  final int id;
  final String name;
  final int size;
  final int downloads;
}

class ReleaseInfo {
  const ReleaseInfo({required this.id, required this.tag, required this.name, required this.body, required this.draft, required this.prerelease, required this.createdAt, required this.url, required this.assets});

  final int id;
  final String tag;
  final String name;
  final String body;
  final bool draft;
  final bool prerelease;
  final String createdAt;
  final String url;
  final List<AssetInfo> assets;

  static ReleaseInfo? fromJson(Object? j) {
    if (j is! Map || j['id'] is! num) return null;
    final assets = <AssetInfo>[
      for (final a in (j['assets'] is List ? j['assets'] as List : const []))
        if (a is Map && a['id'] is num) AssetInfo(id: (a['id'] as num).toInt(), name: '${a['name']}', size: (a['size'] as num?)?.toInt() ?? 0, downloads: (a['download_count'] as num?)?.toInt() ?? 0),
    ];
    return ReleaseInfo(
      id: (j['id'] as num).toInt(),
      tag: '${j['tag_name']}',
      name: '${j['name'] ?? ''}',
      body: '${j['body'] ?? ''}',
      draft: j['draft'] == true,
      prerelease: j['prerelease'] == true,
      createdAt: '${j['created_at'] ?? ''}',
      url: '${j['html_url'] ?? ''}',
      assets: assets,
    );
  }
}

class DeploymentInfo {
  const DeploymentInfo({required this.id, required this.environment, required this.ref, required this.sha, required this.createdAt, this.state});

  final int id;
  final String environment;
  final String ref;
  final String sha;
  final String createdAt;
  final String? state; // success | failure | in_progress ... (latest status)
}

/// Content type for an upload by file name. Unknown = application/octet-stream. Pure, tested.
String guessContentType(String fileName) {
  final n = fileName.toLowerCase();
  const map = {
    '.apk': 'application/vnd.android.package-archive',
    '.aab': 'application/octet-stream',
    '.zip': 'application/zip',
    '.json': 'application/json',
    '.txt': 'text/plain',
    '.md': 'text/markdown',
    '.pdf': 'application/pdf',
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.gz': 'application/gzip',
    '.sha256': 'text/plain',
  };
  for (final e in map.entries) {
    if (n.endsWith(e.key)) return e.value;
  }
  return 'application/octet-stream';
}

/// A tag name GitHub accepts (simple rule: no spaces, no control or git-special characters, not empty, not ending with / or .lock).
bool isValidTagName(String t) {
  if (t.isEmpty || t.length > 200) return false;
  if (RegExp(r'[\s~^:?*\[\\]|\.\.|@\{|//').hasMatch(t)) return false;
  if (t.startsWith('/') || t.endsWith('/') || t.endsWith('.') || t.endsWith('.lock') || t.startsWith('-')) return false;
  return true;
}

class GitHubReleases {
  GitHubReleases(this.api);

  final GitHubApi api;

  String _p(GitHubRepo r) => '/repos/${r.fullName}';

  Future<List<ReleaseInfo>> list(GitHubRepo repo, {int count = 30}) async {
    final r = await api.get('${_p(repo)}/releases', query: {'per_page': '$count'});
    return r.list.map(ReleaseInfo.fromJson).whereType<ReleaseInfo>().toList();
  }

  Future<ReleaseInfo?> byTag(GitHubRepo repo, String tag) async {
    try {
      final r = await api.get('${_p(repo)}/releases/tags/${Uri.encodeComponent(tag)}');
      return ReleaseInfo.fromJson(r.json);
    } on GitHubApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  Future<List<String>> tags(GitHubRepo repo) async {
    final r = await api.get('${_p(repo)}/tags', query: {'per_page': '100'});
    return [for (final t in r.list) if (t is Map && t['name'] is String) t['name'] as String];
  }

  /// Creates a release (and its tag from [target] when the tag is new). One release per tag: if the tag already has a release the
  /// user is told. After a lost answer the release is looked up by its tag and never created twice.
  Future<ReleaseInfo> create(GitHubRepo repo, {required String tag, required String target, String name = '', String body = '', bool draft = false, bool prerelease = false}) async {
    if (!isValidTagName(tag)) throw const GitHubApiException(422, 'That tag name is not valid. Use letters, numbers, dots and dashes, for example v1.0.0.');
    if (await byTag(repo, tag) != null) throw GitHubApiException(422, 'A release for the tag "$tag" already exists. Choose a new tag.');
    try {
      final r = await api.request('POST', '${_p(repo)}/releases', json: {'tag_name': tag, 'target_commitish': target, 'name': name.isEmpty ? tag : name, 'body': body, 'draft': draft, 'prerelease': prerelease});
      return ReleaseInfo.fromJson(r.json) ?? (throw const GitHubApiException(201, 'GitHub created the release but sent an unexpected answer.'));
    } on OutcomeUnknown {
      final found = await byTag(repo, tag);
      if (found != null) return found;
      // drafts are not found by tag: look in the list
      final all = await list(repo, count: 10);
      for (final r in all) {
        if (r.tag == tag) return r;
      }
      rethrow;
    }
  }

  /// Uploads one file to a release. Same name twice is refused by GitHub (422). A lost answer is checked by name and size.
  Future<AssetInfo> uploadAsset(GitHubRepo repo, ReleaseInfo release, String fileName, List<int> bytes) async {
    if (bytes.isEmpty) throw const GitHubApiException(422, 'This file is empty.');
    try {
      final r = await api.upload('${_p(repo)}/releases/${release.id}/assets', bytes, contentType: guessContentType(fileName), query: {'name': fileName});
      return AssetInfo(id: (r.json['id'] as num?)?.toInt() ?? 0, name: '${r.json['name'] ?? fileName}', size: (r.json['size'] as num?)?.toInt() ?? bytes.length, downloads: 0);
    } on OutcomeUnknown {
      final assets = await api.get('${_p(repo)}/releases/${release.id}/assets', query: {'per_page': '100'});
      for (final a in assets.list) {
        if (a is Map && a['name'] == fileName && (a['size'] as num?)?.toInt() == bytes.length && a['state'] != 'starter') {
          return AssetInfo(id: (a['id'] as num?)?.toInt() ?? 0, name: fileName, size: bytes.length, downloads: 0);
        }
      }
      rethrow;
    }
  }

  /// Bytes of a release file (limit 100 MB).
  Future<List<int>> downloadAsset(GitHubRepo repo, int assetId) => api.download('${_p(repo)}/releases/assets/$assetId', maxBytes: 100 * 1024 * 1024, accept: 'application/octet-stream');

  // ------------------------------------------------------------ read-only information

  Future<List<DeploymentInfo>> deployments(GitHubRepo repo, {int count = 15}) async {
    final r = await api.get('${_p(repo)}/deployments', query: {'per_page': '$count'});
    final out = <DeploymentInfo>[];
    for (final d in r.list) {
      if (d is! Map || d['id'] is! num) continue;
      final id = (d['id'] as num).toInt();
      String? state;
      try {
        final s = await api.get('${_p(repo)}/deployments/$id/statuses', query: {'per_page': '1'});
        if (s.list.isNotEmpty && s.list.first is Map) state = '${(s.list.first as Map)['state']}';
      } on GitHubApiException {
        state = null;
      }
      out.add(DeploymentInfo(id: id, environment: '${d['environment']}', ref: '${d['ref']}', sha: '${d['sha']}', createdAt: '${d['created_at'] ?? ''}', state: state));
    }
    return out;
  }

  Future<List<String>> environments(GitHubRepo repo) async {
    final r = await api.get('${_p(repo)}/environments');
    final l = r.json['environments'];
    return l is! List ? const [] : [for (final e in l) if (e is Map && e['name'] is String) e['name'] as String];
  }
}
