import 'github_api.dart';
import 'github_danger.dart';
import 'github_http.dart';
import 'github_repos.dart';

/// CS9: pull requests and issues through the official REST API (app permissions: Pull requests, Issues, Contents, Checks read).
/// Merging needs a typed confirmation (enforced in GitHubApi). Create actions are never repeated blindly: after a lost answer
/// the service first looks whether the item already exists.

class IssueInfo {
  const IssueInfo({required this.number, required this.title, required this.body, required this.state, required this.user, required this.labels, required this.comments, required this.createdAt, required this.url, this.isPull = false});

  final int number;
  final String title;
  final String body;
  final String state; // open | closed
  final String user;
  final List<String> labels;
  final int comments;
  final String createdAt;
  final String url;
  final bool isPull;

  bool get open => state == 'open';

  static IssueInfo? fromJson(Object? j) {
    if (j is! Map || j['number'] is! num) return null;
    final labels = <String>[for (final l in (j['labels'] is List ? j['labels'] as List : const [])) if (l is Map) '${l['name']}' else '$l'];
    return IssueInfo(
      number: (j['number'] as num).toInt(),
      title: '${j['title']}',
      body: '${j['body'] ?? ''}',
      state: '${j['state']}',
      user: '${(j['user'] as Map?)?['login'] ?? ''}',
      labels: labels,
      comments: (j['comments'] as num?)?.toInt() ?? 0,
      createdAt: '${j['created_at'] ?? ''}',
      url: '${j['html_url'] ?? ''}',
      isPull: j['pull_request'] != null,
    );
  }
}

class PullInfo {
  const PullInfo({required this.number, required this.title, required this.body, required this.state, required this.draft, required this.merged, required this.mergeable, required this.mergeableState, required this.headRef, required this.headSha, required this.baseRef, required this.user, required this.url, required this.changedFiles, required this.additions, required this.deletions, required this.createdAt});

  final int number;
  final String title;
  final String body;
  final String state;
  final bool draft;
  final bool merged;
  final bool? mergeable; // null = GitHub is still calculating
  final String mergeableState; // clean | dirty (conflicts) | blocked | behind | unstable | unknown ...
  final String headRef;
  final String headSha;
  final String baseRef;
  final String user;
  final String url;
  final int changedFiles;
  final int additions;
  final int deletions;
  final String createdAt;

  bool get open => state == 'open' && !merged;
  bool get hasConflicts => mergeableState == 'dirty' || mergeable == false;

  static PullInfo? fromJson(Object? j) {
    if (j is! Map || j['number'] is! num) return null;
    final head = j['head'] as Map?;
    final base = j['base'] as Map?;
    return PullInfo(
      number: (j['number'] as num).toInt(),
      title: '${j['title']}',
      body: '${j['body'] ?? ''}',
      state: '${j['state']}',
      draft: j['draft'] == true,
      merged: j['merged'] == true || j['merged_at'] != null,
      mergeable: j['mergeable'] as bool?,
      mergeableState: '${j['mergeable_state'] ?? 'unknown'}',
      headRef: '${head?['ref'] ?? ''}',
      headSha: '${head?['sha'] ?? ''}',
      baseRef: '${base?['ref'] ?? ''}',
      user: '${(j['user'] as Map?)?['login'] ?? ''}',
      url: '${j['html_url'] ?? ''}',
      changedFiles: (j['changed_files'] as num?)?.toInt() ?? 0,
      additions: (j['additions'] as num?)?.toInt() ?? 0,
      deletions: (j['deletions'] as num?)?.toInt() ?? 0,
      createdAt: '${j['created_at'] ?? ''}',
    );
  }
}

class CommentInfo {
  const CommentInfo({required this.id, required this.user, required this.body, required this.createdAt});

  final int id;
  final String user;
  final String body;
  final String createdAt;
}

class PullFile {
  const PullFile({required this.filename, required this.status, required this.additions, required this.deletions, required this.patch});

  final String filename;
  final String status;
  final int additions;
  final int deletions;
  final String patch; // empty for binary / very large files
}

class ReviewInfo {
  const ReviewInfo({required this.user, required this.state, required this.body});

  final String user;
  final String state; // APPROVED | CHANGES_REQUESTED | COMMENTED ...
  final String body;
}

class CompareInfo {
  const CompareInfo({required this.aheadBy, required this.behindBy, required this.files});

  final int aheadBy;
  final int behindBy;
  final int files;
}

enum ChecksState { none, pending, failing, passing }

class ChecksSummary {
  const ChecksSummary(this.state, this.lines);

  final ChecksState state;
  final List<String> lines; // "name: result"
}

/// Combines check runs and the old commit status into one state. Pure, tested.
ChecksSummary summarizeChecks(List<({String name, String status, String? conclusion})> runs, String? combinedStatus) {
  final lines = <String>[];
  var pending = false;
  var failing = false;
  for (final r in runs) {
    if (r.status != 'completed') {
      pending = true;
      lines.add('${r.name}: ${r.status.replaceAll('_', ' ')}');
    } else {
      final c = r.conclusion ?? 'done';
      if (c == 'failure' || c == 'timed_out' || c == 'cancelled' || c == 'action_required') failing = true;
      lines.add('${r.name}: $c');
    }
  }
  if (combinedStatus == 'failure' || combinedStatus == 'error') failing = true;
  if (combinedStatus == 'pending') pending = true;
  final any = runs.isNotEmpty || (combinedStatus != null && combinedStatus != '');
  final state = !any ? ChecksState.none : failing ? ChecksState.failing : pending ? ChecksState.pending : ChecksState.passing;
  return ChecksSummary(state, lines);
}

enum PatchKind { meta, hunk, add, remove, context }

class PatchLine {
  const PatchLine(this.kind, this.text, {this.oldNo, this.newNo});

  final PatchKind kind;
  final String text;
  final int? oldNo;
  final int? newNo;
}

/// Splits the unified diff of one file into coloured lines with line numbers. Pure, tested.
List<PatchLine> parseUnifiedPatch(String patch) {
  final out = <PatchLine>[];
  if (patch.isEmpty) return out;
  var o = 0;
  var n = 0;
  for (final line in patch.split('\n')) {
    final h = RegExp(r'^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@').firstMatch(line);
    if (h != null) {
      o = int.parse(h.group(1)!);
      n = int.parse(h.group(2)!);
      out.add(PatchLine(PatchKind.hunk, line));
    } else if (line.startsWith('+')) {
      out.add(PatchLine(PatchKind.add, line.substring(1), newNo: n++));
    } else if (line.startsWith('-')) {
      out.add(PatchLine(PatchKind.remove, line.substring(1), oldNo: o++));
    } else if (line.startsWith('\\')) {
      out.add(PatchLine(PatchKind.meta, line));
    } else {
      out.add(PatchLine(PatchKind.context, line.startsWith(' ') ? line.substring(1) : line, oldNo: o++, newNo: n++));
    }
  }
  return out;
}

class GitHubCollab {
  GitHubCollab(this.api);

  final GitHubApi api;

  String _p(GitHubRepo r) => '/repos/${r.fullName}';

  List<T> _map<T>(List<dynamic> l, T? Function(Object?) f) => l.map(f).whereType<T>().toList();

  // ------------------------------------------------------------ issues

  /// Issues only (GitHub's issue list also contains pull requests; they are removed here).
  Future<List<IssueInfo>> issues(GitHubRepo repo, {String state = 'open', int count = 50}) async {
    final r = await api.get('${_p(repo)}/issues', query: {'state': state, 'per_page': '$count', 'sort': 'created', 'direction': 'desc'});
    return _map(r.list, IssueInfo.fromJson).where((i) => !i.isPull).toList();
  }

  Future<IssueInfo> issue(GitHubRepo repo, int number) async {
    final r = await api.get('${_p(repo)}/issues/$number');
    return IssueInfo.fromJson(r.json) ?? (throw const GitHubApiException(200, 'GitHub did not answer as expected.'));
  }

  Future<IssueInfo> createIssue(GitHubRepo repo, {required String title, String body = '', List<String> labels = const [], DateTime? now}) async {
    final started = (now ?? DateTime.now()).toUtc().subtract(const Duration(seconds: 10));
    try {
      final r = await api.request('POST', '${_p(repo)}/issues', json: {'title': title, 'body': body, if (labels.isNotEmpty) 'labels': labels});
      return IssueInfo.fromJson(r.json) ?? (throw const GitHubApiException(201, 'GitHub created the issue but sent an unexpected answer.'));
    } on OutcomeUnknown {
      final recent = await issues(repo, state: 'all', count: 10);
      for (final i in recent) {
        final t = DateTime.tryParse(i.createdAt);
        if (i.title == title && t != null && t.isAfter(started)) return i; // it was created
      }
      rethrow;
    }
  }

  /// Title / body / state / labels. Closing and reopening use state "closed" / "open".
  Future<void> updateIssue(GitHubRepo repo, int number, {String? title, String? body, String? state, List<String>? labels}) =>
      api.request('PATCH', '${_p(repo)}/issues/$number', json: {if (title != null) 'title': title, if (body != null) 'body': body, if (state != null) 'state': state, if (labels != null) 'labels': labels});

  Future<List<CommentInfo>> comments(GitHubRepo repo, int number) async {
    final r = await api.get('${_p(repo)}/issues/$number/comments', query: {'per_page': '100'});
    return [
      for (final c in r.list)
        if (c is Map && c['id'] is num) CommentInfo(id: (c['id'] as num).toInt(), user: '${(c['user'] as Map?)?['login'] ?? ''}', body: '${c['body'] ?? ''}', createdAt: '${c['created_at'] ?? ''}'),
    ];
  }

  /// Works for issues AND pull requests. A lost answer is checked, never repeated.
  Future<void> addComment(GitHubRepo repo, int number, String body, {DateTime? now}) async {
    final started = (now ?? DateTime.now()).toUtc().subtract(const Duration(seconds: 10));
    try {
      await api.request('POST', '${_p(repo)}/issues/$number/comments', json: {'body': body});
    } on OutcomeUnknown {
      final list = await comments(repo, number);
      for (final c in list.reversed) {
        final t = DateTime.tryParse(c.createdAt);
        if (c.body == body && t != null && t.isAfter(started)) return;
      }
      rethrow;
    }
  }

  Future<List<String>> labels(GitHubRepo repo) async {
    final r = await api.get('${_p(repo)}/labels', query: {'per_page': '100'});
    return [for (final l in r.list) if (l is Map && l['name'] is String) l['name'] as String];
  }

  // ------------------------------------------------------------ pull requests

  Future<List<PullInfo>> pulls(GitHubRepo repo, {String state = 'open', int count = 50}) async {
    final r = await api.get('${_p(repo)}/pulls', query: {'state': state, 'per_page': '$count', 'sort': 'created', 'direction': 'desc'});
    return _map(r.list, PullInfo.fromJson);
  }

  Future<PullInfo> pull(GitHubRepo repo, int number) async {
    final r = await api.get('${_p(repo)}/pulls/$number');
    return PullInfo.fromJson(r.json) ?? (throw const GitHubApiException(200, 'GitHub did not answer as expected.'));
  }

  Future<CompareInfo> compare(GitHubRepo repo, String base, String head) async {
    final r = await api.get('${_p(repo)}/compare/${Uri.encodeComponent(base)}...${Uri.encodeComponent(head)}');
    final files = r.json['files'];
    return CompareInfo(aheadBy: (r.json['ahead_by'] as num?)?.toInt() ?? 0, behindBy: (r.json['behind_by'] as num?)?.toInt() ?? 0, files: files is List ? files.length : 0);
  }

  /// Opens a pull request. If GitHub already has one for this head and base it says so (422); after a lost answer the existing one is returned.
  Future<PullInfo> createPull(GitHubRepo repo, {required String title, required String head, required String base, String body = '', bool draft = false}) async {
    try {
      final r = await api.request('POST', '${_p(repo)}/pulls', json: {'title': title, 'head': head, 'base': base, 'body': body, 'draft': draft});
      return PullInfo.fromJson(r.json) ?? (throw const GitHubApiException(201, 'GitHub created the pull request but sent an unexpected answer.'));
    } on OutcomeUnknown {
      final r = await api.get('${_p(repo)}/pulls', query: {'head': '${repo.owner}:$head', 'base': base, 'state': 'all'});
      final existing = _map(r.list, PullInfo.fromJson);
      if (existing.isNotEmpty) return existing.first;
      rethrow;
    }
  }

  Future<void> updatePull(GitHubRepo repo, int number, {String? title, String? body, String? state}) =>
      api.request('PATCH', '${_p(repo)}/pulls/$number', json: {if (title != null) 'title': title, if (body != null) 'body': body, if (state != null) 'state': state});

  Future<List<PullFile>> files(GitHubRepo repo, int number) async {
    final r = await api.get('${_p(repo)}/pulls/$number/files', query: {'per_page': '100'});
    return [
      for (final f in r.list)
        if (f is Map)
          PullFile(filename: '${f['filename']}', status: '${f['status']}', additions: (f['additions'] as num?)?.toInt() ?? 0, deletions: (f['deletions'] as num?)?.toInt() ?? 0, patch: '${f['patch'] ?? ''}'),
    ];
  }

  Future<List<ReviewInfo>> reviews(GitHubRepo repo, int number) async {
    final r = await api.get('${_p(repo)}/pulls/$number/reviews', query: {'per_page': '100'});
    return [for (final v in r.list) if (v is Map) ReviewInfo(user: '${(v['user'] as Map?)?['login'] ?? ''}', state: '${v['state']}', body: '${v['body'] ?? ''}')];
  }

  /// event: APPROVE | REQUEST_CHANGES | COMMENT. (GitHub does not let you approve your own pull request.)
  Future<void> submitReview(GitHubRepo repo, int number, String event, String body) {
    assert(const {'APPROVE', 'REQUEST_CHANGES', 'COMMENT'}.contains(event));
    return api.request('POST', '${_p(repo)}/pulls/$number/reviews', json: {'event': event, if (body.isNotEmpty) 'body': body});
  }

  Future<void> requestReviewers(GitHubRepo repo, int number, List<String> logins) => api.request('POST', '${_p(repo)}/pulls/$number/requested_reviewers', json: {'reviewers': logins});

  /// Merge. Needs the typed confirmation (owner/repo). The head sha is sent, so GitHub refuses (409) if somebody pushed meanwhile.
  /// A lost answer is checked: the pull request is merged or not.
  Future<void> merge(GitHubRepo repo, PullInfo pr, {required String method, required DangerConfirmation confirm}) async {
    assert(const {'merge', 'squash', 'rebase'}.contains(method));
    try {
      await api.request('PUT', '${_p(repo)}/pulls/${pr.number}/merge', json: {'merge_method': method, 'sha': pr.headSha}, confirm: confirm);
    } on GitHubApiException catch (e) {
      if (e.status == 409) throw const RemoteChanged('The pull request');
      rethrow;
    } on OutcomeUnknown {
      final now = await pull(repo, pr.number);
      if (!now.merged) rethrow;
    }
  }

  Future<ChecksSummary> checks(GitHubRepo repo, String sha) async {
    final runs = <({String name, String status, String? conclusion})>[];
    final cr = await api.get('${_p(repo)}/commits/$sha/check-runs', query: {'per_page': '50'});
    final list = cr.json['check_runs'];
    if (list is List) {
      for (final c in list) {
        if (c is Map) runs.add((name: '${c['name']}', status: '${c['status']}', conclusion: c['conclusion'] as String?));
      }
    }
    String? combined;
    try {
      final st = await api.get('${_p(repo)}/commits/$sha/status');
      final total = (st.json['total_count'] as num?)?.toInt() ?? 0;
      if (total > 0) combined = '${st.json['state']}';
    } on GitHubApiException {
      combined = null; // statuses permission missing: the check runs alone are shown
    }
    return summarizeChecks(runs, combined);
  }
}
