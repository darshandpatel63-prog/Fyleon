import 'dart:convert';
import 'dart:typed_data';

import 'github_api.dart';
import 'github_backup_plan.dart';
import 'github_http.dart';

/// CS7: repositories, files, branches, commits. Everything goes through [GitHubApi] (silent token renewal, no blind retry of
/// changes, danger guard). Only repositories the Fyleon GitHub App is installed on are visible - that is GitHub's rule.

class GitHubRepo {
  const GitHubRepo({required this.id, required this.owner, required this.name, required this.isPrivate, required this.defaultBranch, required this.description, required this.htmlUrl, this.canPush = true, this.installationId});

  final int id;
  final String owner;
  final String name;
  final bool isPrivate;
  final String defaultBranch;
  final String description;
  final String htmlUrl;
  final bool canPush;

  /// Installation that gives access to this repository (for the "change access" link).
  final int? installationId;

  String get fullName => '$owner/$name';

  static GitHubRepo? fromJson(Object? j, {int? installationId}) {
    if (j is! Map || j['id'] is! num || j['name'] is! String) return null;
    final owner = j['owner'];
    final perms = j['permissions'];
    return GitHubRepo(
      id: (j['id'] as num).toInt(),
      owner: owner is Map ? '${owner['login']}' : '',
      name: j['name'] as String,
      isPrivate: j['private'] == true,
      defaultBranch: '${j['default_branch'] ?? 'main'}',
      description: '${j['description'] ?? ''}',
      htmlUrl: '${j['html_url'] ?? ''}',
      canPush: perms is Map ? perms['push'] != false : true,
      installationId: installationId,
    );
  }
}

class RepoEntry {
  const RepoEntry({required this.name, required this.path, required this.isDir, required this.size, required this.sha});

  final String name;
  final String path;
  final bool isDir;
  final int size;
  final String sha;
}

class RepoFile {
  const RepoFile({required this.path, required this.sha, required this.bytes});

  final String path;
  final String sha;
  final Uint8List bytes;
}

class RepoCommit {
  const RepoCommit({required this.sha, required this.message, required this.author, required this.date});

  final String sha;
  final String message;
  final String author;
  final String date;
}

class RemoteChanged implements Exception {
  const RemoteChanged([this.what = 'The branch']);

  final String what;

  @override
  String toString() => '$what changed on GitHub while Fyleon was preparing the upload. Nothing was overwritten. Check the branch and try again.';
}

class RepoNotAccessible implements Exception {
  const RepoNotAccessible(this.fullName);

  final String fullName;

  @override
  String toString() => 'Fyleon cannot see $fullName. On github.com add it to the Fyleon installation (Settings > Applications > Fyleon > Configure > Repository access).';
}

String _encPath(String p) => p.split('/').where((s) => s.isNotEmpty).map(Uri.encodeComponent).join('/');

class GitHubRepos {
  GitHubRepos(this.api);

  final GitHubApi api;

  // ------------------------------------------------------------ list / create

  /// All repositories the app can use, over all installations (max [maxPages] pages of 100 per installation).
  Future<List<GitHubRepo>> list(List<GitHubInstallation> installations, {int maxPages = 5}) async {
    final out = <GitHubRepo>[];
    final seen = <int>{};
    for (final inst in installations) {
      for (var page = 1; page <= maxPages; page++) {
        final r = await api.get('/user/installations/${inst.id}/repositories', query: {'per_page': '100', 'page': '$page'});
        final items = r.json['repositories'];
        if (items is! List || items.isEmpty) break;
        for (final e in items) {
          final repo = GitHubRepo.fromJson(e, installationId: inst.id);
          if (repo != null && seen.add(repo.id)) out.add(repo);
        }
        if (items.length < 100) break;
      }
    }
    out.sort((a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
    return out;
  }

  /// Creates a repository for the signed-in user ([org] null) or in an organization. NEVER repeated blindly: if the connection
  /// drops after sending, it first checks whether the repository now exists.
  Future<GitHubRepo> create({required String name, required String owner, String? org, String description = '', bool isPrivate = true}) async {
    final clean = name.trim();
    if (!RegExp(r'^[A-Za-z0-9._-]{1,100}$').hasMatch(clean) || clean == '.' || clean == '..') {
      throw const GitHubApiException(422, 'A repository name may only use letters, numbers, dot, dash and underscore.');
    }
    final path = org == null ? '/user/repos' : '/orgs/$org/repos';
    final body = {'name': clean, 'description': description, 'private': isPrivate, 'auto_init': true};
    try {
      final r = await api.request('POST', path, json: body);
      return GitHubRepo.fromJson(r.json) ?? (throw const GitHubApiException(201, 'GitHub created the repository but sent an unexpected answer.'));
    } on OutcomeUnknown {
      final existing = await _tryGet(org ?? owner, clean);
      if (existing != null) return existing;
      rethrow;
    }
  }

  Future<GitHubRepo?> _tryGet(String owner, String name) async {
    try {
      final r = await api.get('/repos/$owner/$name');
      return GitHubRepo.fromJson(r.json);
    } on GitHubApiException catch (e) {
      if (e.status == 404 || e.status == 403) return null;
      rethrow;
    }
  }

  /// Can Fyleon see this repository now? (A new repository is visible at once when the installation is "All repositories".)
  Future<GitHubRepo> requireAccess(String owner, String name) async {
    final r = await _tryGet(owner, name);
    if (r == null) throw RepoNotAccessible('$owner/$name');
    return r;
  }

  // ------------------------------------------------------------ files

  Future<List<RepoEntry>> listFolder(GitHubRepo repo, String path, String branch) async {
    final r = await api.get('/repos/${repo.fullName}/contents/${_encPath(path)}', query: {'ref': branch});
    final list = r.list;
    final out = <RepoEntry>[
      for (final e in list)
        if (e is Map && e['name'] is String)
          RepoEntry(name: e['name'] as String, path: '${e['path']}', isDir: e['type'] == 'dir', size: (e['size'] as num?)?.toInt() ?? 0, sha: '${e['sha']}'),
    ];
    out.sort((a, b) => a.isDir != b.isDir ? (a.isDir ? -1 : 1) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  Future<RepoFile> readFile(GitHubRepo repo, String path, String branch) async {
    final r = await api.get('/repos/${repo.fullName}/contents/${_encPath(path)}', query: {'ref': branch});
    final j = r.json;
    if (j['type'] != 'file') throw const GitHubApiException(400, 'This is a folder, not a file.');
    final content = '${j['content'] ?? ''}'.replaceAll('\n', '');
    if (j['encoding'] != 'base64' || (content.isEmpty && ((j['size'] as num?) ?? 0) > 0)) {
      throw const GitHubApiException(413, 'This file is too large to open this way (over 1 MB). Download the repository instead.');
    }
    return RepoFile(path: path, sha: '${j['sha']}', bytes: base64Decode(content));
  }

  /// Creates or updates ONE file as one commit. [sha] = the sha you read (required to update; GitHub refuses if the file changed meanwhile).
  /// On a lost connection it checks the real state before reporting: the commit is never sent twice.
  Future<String> writeFile(GitHubRepo repo, String path, List<int> bytes, {required String branch, required String message, String? sha}) async {
    final body = {'message': message, 'content': base64Encode(bytes), 'branch': branch, if (sha != null) 'sha': sha};
    try {
      final r = await api.request('PUT', '/repos/${repo.fullName}/contents/${_encPath(path)}', json: body);
      return '${(r.json['commit'] as Map?)?['sha'] ?? ''}';
    } on GitHubApiException catch (e) {
      if (e.status == 409 || (e.status == 422 && sha != null)) throw const RemoteChanged('This file');
      rethrow;
    } on OutcomeUnknown {
      try {
        final now = await readFile(repo, path, branch);
        if (gitBlobSha(bytes) == now.sha) return ''; // it was applied
      } on GitHubApiException {
        // not there: not applied
      }
      rethrow;
    }
  }

  // ------------------------------------------------------------ branches and commits

  Future<List<String>> branches(GitHubRepo repo) async {
    final r = await api.get('/repos/${repo.fullName}/branches', query: {'per_page': '100'});
    return [for (final b in r.list) if (b is Map && b['name'] is String) b['name'] as String];
  }

  /// Sha of the branch head, or null when the branch does not exist.
  Future<String?> branchHead(GitHubRepo repo, String branch) async {
    try {
      final r = await api.get('/repos/${repo.fullName}/git/ref/heads/${_encPath(branch)}');
      return (r.json['object'] as Map?)?['sha'] as String?;
    } on GitHubApiException catch (e) {
      if (e.status == 404) return null;
      if (e.status == 409) throw const GitHubApiException(409, 'This repository is empty. Create a first file (for example a README) on github.com first.');
      rethrow;
    }
  }

  /// Makes sure [branch] exists (created from [from]). Safe to call twice.
  Future<String> ensureBranch(GitHubRepo repo, String branch, {required String from}) async {
    final head = await branchHead(repo, branch);
    if (head != null) return head;
    final base = await branchHead(repo, from);
    if (base == null) throw GitHubApiException(404, 'The branch "$from" does not exist.');
    try {
      await api.request('POST', '/repos/${repo.fullName}/git/refs', json: {'ref': 'refs/heads/$branch', 'sha': base});
    } on OutcomeUnknown {
      final again = await branchHead(repo, branch);
      if (again == null) rethrow;
      return again;
    } on GitHubApiException catch (e) {
      if (e.status == 422) {
        final again = await branchHead(repo, branch); // created a moment ago by a repeated tap
        if (again != null) return again;
      }
      rethrow;
    }
    return base;
  }

  Future<List<RepoCommit>> history(GitHubRepo repo, String branch, {int count = 20}) async {
    final r = await api.get('/repos/${repo.fullName}/commits', query: {'sha': branch, 'per_page': '$count'});
    return [
      for (final c in r.list)
        if (c is Map && c['sha'] is String)
          RepoCommit(
            sha: c['sha'] as String,
            message: '${(c['commit'] as Map?)?['message'] ?? ''}'.split('\n').first,
            author: '${((c['commit'] as Map?)?['author'] as Map?)?['name'] ?? ''}',
            date: '${((c['commit'] as Map?)?['author'] as Map?)?['date'] ?? ''}',
          ),
    ];
  }

  /// All files of a branch (path + blob sha). Fails clearly when GitHub had to cut the list (huge repository).
  Future<List<RemoteBlob>> remoteTree(GitHubRepo repo, String branch) async {
    final head = await branchHead(repo, branch);
    if (head == null) return const [];
    final c = await api.get('/repos/${repo.fullName}/git/commits/$head');
    final tree = (c.json['tree'] as Map?)?['sha'] as String?;
    if (tree == null) throw const GitHubApiException(500, 'GitHub did not answer as expected.');
    final t = await api.get('/repos/${repo.fullName}/git/trees/$tree', query: {'recursive': '1'});
    if (t.json['truncated'] == true) throw const GitHubApiException(413, 'This repository is too big to compare inside the app.');
    final items = t.json['tree'];
    if (items is! List) return const [];
    return [for (final e in items) if (e is Map && e['type'] == 'blob') RemoteBlob('${e['path']}', '${e['sha']}')];
  }

  // ------------------------------------------------------------ upload (backup / many files in ONE commit)

  /// Uploads [files] (path -> bytes) as ONE commit on [branch] (created from [createFrom] when missing).
  /// Never forces: if somebody else changed the branch meanwhile, [RemoteChanged] is thrown and nothing is overwritten.
  /// [onProgress] gets (done, total) steps. Returns the new commit sha.
  Future<String> commitFiles(GitHubRepo repo, {required String branch, required String createFrom, required Map<String, Uint8List> files, required String message, void Function(int done, int total)? onProgress}) async {
    if (files.isEmpty) throw const GitHubApiException(400, 'There is nothing to upload.');
    final head = await ensureBranch(repo, branch, from: createFrom);
    final baseCommit = await api.get('/repos/${repo.fullName}/git/commits/$head');
    final baseTree = (baseCommit.json['tree'] as Map?)?['sha'] as String?;
    if (baseTree == null) throw const GitHubApiException(500, 'GitHub did not answer as expected.');

    final total = files.length + 3;
    var done = 0;
    final entries = <Map<String, String>>[];
    for (final e in files.entries) {
      final sha = await _blob(repo, e.value);
      entries.add({'path': e.key, 'mode': '100644', 'type': 'blob', 'sha': sha});
      onProgress?.call(++done, total);
    }
    final tree = await api.request('POST', '/repos/${repo.fullName}/git/trees', json: {'base_tree': baseTree, 'tree': entries});
    onProgress?.call(++done, total);
    final treeSha = '${tree.json['sha']}';
    final commit = await api.request('POST', '/repos/${repo.fullName}/git/commits', json: {'message': message, 'tree': treeSha, 'parents': [head]});
    onProgress?.call(++done, total);
    final commitSha = '${commit.json['sha']}';

    try {
      await api.request('PATCH', '/repos/${repo.fullName}/git/refs/heads/${_encPath(branch)}', json: {'sha': commitSha, 'force': false});
    } on GitHubApiException catch (e) {
      if (e.status == 422 || e.status == 409) throw const RemoteChanged('The branch');
      rethrow;
    } on OutcomeUnknown {
      final now = await branchHead(repo, branch);
      if (now != commitSha) rethrow; // not applied: nothing changed on the branch
    }
    onProgress?.call(++done, total);
    return commitSha;
  }

  Future<String> _blob(GitHubRepo repo, Uint8List data) async {
    try {
      final r = await api.request('POST', '/repos/${repo.fullName}/git/blobs', json: {'content': base64Encode(data), 'encoding': 'base64'});
      return '${r.json['sha']}';
    } on OutcomeUnknown {
      // A blob is only stored data (invisible until a commit uses it), so checking and repeating cannot duplicate anything visible.
      final sha = gitBlobSha(data);
      try {
        await api.get('/repos/${repo.fullName}/git/blobs/$sha');
        return sha;
      } on GitHubApiException catch (e) {
        if (e.status != 404) rethrow;
      }
      final r = await api.request('POST', '/repos/${repo.fullName}/git/blobs', json: {'content': base64Encode(data), 'encoding': 'base64'});
      return '${r.json['sha']}';
    }
  }

  // ------------------------------------------------------------ download

  /// Reads all files of a branch into memory (limits: 300 files, 40 MB). Used to copy a repository into a folder.
  Future<Map<String, Uint8List>> downloadAll(GitHubRepo repo, String branch, {void Function(int done, int total)? onProgress}) async {
    final tree = await remoteTree(repo, branch);
    if (tree.length > 300) throw const GitHubApiException(413, 'This repository has more than 300 files. Downloading it inside the app is not supported yet.');
    final out = <String, Uint8List>{};
    var bytes = 0;
    for (var i = 0; i < tree.length; i++) {
      final b = tree[i];
      final r = await api.get('/repos/${repo.fullName}/git/blobs/${b.sha}');
      final data = base64Decode('${r.json['content'] ?? ''}'.replaceAll('\n', ''));
      bytes += data.length;
      if (bytes > 40 * 1024 * 1024) throw const GitHubApiException(413, 'This repository is bigger than 40 MB. Downloading it inside the app is not supported yet.');
      out[b.path] = data;
      onProgress?.call(i + 1, tree.length);
    }
    return out;
  }
}
