import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Result of one HTTPS call (JSON body already decoded; {} when the body is not a JSON object).
class HttpResult {
  const HttpResult(this.status, this.json, this.headers, {this.list = const []});

  final int status;
  final Map<String, dynamic> json;

  /// The body when GitHub answers with a JSON array (repository lists, runs ...).
  final List<dynamic> list;

  /// Header names in lower case.
  final Map<String, String> headers;
}

/// Bytes of a download (workflow logs, artifacts).
class HttpBytes {
  const HttpBytes(this.status, this.bytes, this.headers);

  final int status;
  final List<int> bytes;
  final Map<String, String> headers;
}

class DownloadTooLarge implements Exception {
  const DownloadTooLarge(this.maxBytes);

  final int maxBytes;

  @override
  String toString() => 'This download is bigger than ${(maxBytes / (1024 * 1024)).round()} MB, which the app does not load.';
}

/// Hosts a GitHub download may be redirected to (pre-signed, short-lived links for logs and artifacts). The token is NEVER sent there.
bool isAllowedDownloadHost(String host) {
  final h = host.toLowerCase();
  return h == 'codeload.github.com' || h.endsWith('.githubusercontent.com') || h.endsWith('.blob.core.windows.net');
}

/// The request could not be completed (no internet, timeout, TLS problem). Whether the server processed it is UNKNOWN.
class GitHubNetworkException implements Exception {
  const GitHubNetworkException([this.message = 'Could not reach GitHub.']);

  final String message;

  @override
  String toString() => message;
}

/// Small interface so the GitHub code can be tested without a network.
abstract class GitHubHttp {
  /// Form POST (device flow, token refresh).
  Future<HttpResult> post(Uri url, Map<String, String> form);

  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}});

  /// GET that returns raw bytes and follows GitHub's redirect to the storage host by hand (token only sent to api.github.com).
  Future<HttpBytes> download(Uri url, {Map<String, String> headers = const {}, int maxBytes = 5 * 1024 * 1024});

  /// Raw bytes POST (release assets go to uploads.github.com).
  Future<HttpResult> upload(Uri url, List<int> bytes, {required String contentType, Map<String, String> headers = const {}});

  /// Any verb with an optional JSON body (GitHub REST API). Throws [GitHubNetworkException] on network failure.
  Future<HttpResult> send(String method, Uri url, {Map<String, String> headers = const {}, Object? jsonBody});
}

/// Hosts Fyleon is allowed to talk to for GitHub. Anything else is refused (privacy rule: data goes only where the user connected).
const allowedGitHubHosts = {'github.com', 'api.github.com', 'uploads.github.com'};

class IoGitHubHttp implements GitHubHttp {
  IoGitHubHttp({this.timeout = const Duration(seconds: 20)});

  final Duration timeout;

  void _check(Uri url) {
    if (url.scheme != 'https' || !allowedGitHubHosts.contains(url.host)) {
      throw ArgumentError('Blocked: only https://github.com and https://api.github.com are allowed.');
    }
  }

  Future<HttpResult> _send(Uri url, String method, {Map<String, String> headers = const {}, String? body, String contentType = 'application/x-www-form-urlencoded'}) async {
    _check(url);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.openUrl(method, url).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      req.headers.set('User-Agent', 'Fyleon');
      headers.forEach(req.headers.set);
      if (body != null) {
        req.headers.set('Content-Type', '$contentType; charset=utf-8');
        req.add(utf8.encode(body));
      }
      final res = await req.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      Map<String, dynamic> json = {};
      List<dynamic> list = const [];
      try {
        final d = jsonDecode(text);
        if (d is Map<String, dynamic>) json = d;
        if (d is List) list = d;
      } catch (_) {}
      final h = <String, String>{};
      res.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(', '));
      return HttpResult(res.statusCode, json, h, list: list);
    } on SocketException {
      throw const GitHubNetworkException();
    } on TimeoutException {
      throw const GitHubNetworkException('GitHub did not answer in time.');
    } on HandshakeException {
      throw const GitHubNetworkException('A secure connection to GitHub could not be made.');
    } on HttpException {
      throw const GitHubNetworkException();
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<HttpResult> upload(Uri url, List<int> bytes, {required String contentType, Map<String, String> headers = const {}}) async {
    _check(url);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.postUrl(url).timeout(timeout);
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set('User-Agent', 'Fyleon');
      headers.forEach(req.headers.set);
      req.headers.set('Content-Type', contentType);
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close().timeout(const Duration(minutes: 10));
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      Map<String, dynamic> json = {};
      try {
        final d = jsonDecode(text);
        if (d is Map<String, dynamic>) json = d;
      } catch (_) {}
      final h = <String, String>{};
      res.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(', '));
      return HttpResult(res.statusCode, json, h);
    } on SocketException {
      throw const GitHubNetworkException();
    } on TimeoutException {
      throw const GitHubNetworkException('GitHub did not answer in time.');
    } on HandshakeException {
      throw const GitHubNetworkException('A secure connection to GitHub could not be made.');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<HttpBytes> download(Uri url, {Map<String, String> headers = const {}, int maxBytes = 5 * 1024 * 1024}) async {
    _check(url);
    var current = url;
    var sendAuth = true;
    for (var hop = 0; hop < 3; hop++) {
      final client = HttpClient()..connectionTimeout = timeout;
      try {
        final req = await client.getUrl(current).timeout(timeout);
        req.followRedirects = false;
        req.headers.set('User-Agent', 'Fyleon');
        if (sendAuth) headers.forEach(req.headers.set);
        final res = await req.close().timeout(timeout);
        if (res.statusCode >= 300 && res.statusCode < 400) {
          final loc = res.headers.value('location');
          await res.drain<void>();
          final next = loc == null ? null : current.resolve(loc);
          if (next == null || next.scheme != 'https' || !(allowedGitHubHosts.contains(next.host) || isAllowedDownloadHost(next.host))) {
            throw const GitHubNetworkException('GitHub sent the download to an address Fyleon does not allow.');
          }
          sendAuth = false; // the pre-signed link carries its own permission; never send the token to another host
          current = next;
          continue;
        }
        final out = <int>[];
        await for (final chunk in res.timeout(timeout)) {
          out.addAll(chunk);
          if (out.length > maxBytes) throw DownloadTooLarge(maxBytes);
        }
        final h = <String, String>{};
        res.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(', '));
        return HttpBytes(res.statusCode, out, h);
      } on SocketException {
        throw const GitHubNetworkException();
      } on TimeoutException {
        throw const GitHubNetworkException('GitHub did not answer in time.');
      } on HandshakeException {
        throw const GitHubNetworkException('A secure connection could not be made.');
      } finally {
        client.close(force: true);
      }
    }
    throw const GitHubNetworkException('Too many redirects.');
  }

  @override
  Future<HttpResult> post(Uri url, Map<String, String> form) =>
      _send(url, 'POST', body: form.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&'));

  @override
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}}) => _send(url, 'GET', headers: headers);

  @override
  Future<HttpResult> send(String method, Uri url, {Map<String, String> headers = const {}, Object? jsonBody}) =>
      _send(url, method, headers: headers, body: jsonBody == null ? null : jsonEncode(jsonBody), contentType: 'application/json');
}
