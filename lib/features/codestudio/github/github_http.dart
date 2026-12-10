import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Result of one HTTPS call (JSON body already decoded; {} when the body is not a JSON object).
class HttpResult {
  const HttpResult(this.status, this.json, this.headers);

  final int status;
  final Map<String, dynamic> json;

  /// Header names in lower case.
  final Map<String, String> headers;
}

/// Small interface so the GitHub code can be tested without a network.
abstract class GitHubHttp {
  Future<HttpResult> post(Uri url, Map<String, String> form);
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}});
}

/// Hosts Fyleon is allowed to talk to for GitHub. Anything else is refused (privacy rule: data goes only where the user connected).
const allowedGitHubHosts = {'github.com', 'api.github.com'};

class IoGitHubHttp implements GitHubHttp {
  IoGitHubHttp({this.timeout = const Duration(seconds: 20)});

  final Duration timeout;

  void _check(Uri url) {
    if (url.scheme != 'https' || !allowedGitHubHosts.contains(url.host)) {
      throw ArgumentError('Blocked: only https://github.com and https://api.github.com are allowed.');
    }
  }

  Future<HttpResult> _send(Uri url, String method, {Map<String, String> headers = const {}, String? body}) async {
    _check(url);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.openUrl(method, url).timeout(timeout);
      req.headers.set('Accept', 'application/json');
      req.headers.set('User-Agent', 'Fyleon');
      headers.forEach(req.headers.set);
      if (body != null) {
        req.headers.contentType = ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
        req.add(utf8.encode(body));
      }
      final res = await req.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      Map<String, dynamic> json = {};
      try {
        final d = jsonDecode(text);
        if (d is Map<String, dynamic>) json = d;
      } catch (_) {}
      final h = <String, String>{};
      res.headers.forEach((k, v) => h[k.toLowerCase()] = v.join(', '));
      return HttpResult(res.statusCode, json, h);
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<HttpResult> post(Uri url, Map<String, String> form) =>
      _send(url, 'POST', body: form.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&'));

  @override
  Future<HttpResult> get(Uri url, {Map<String, String> headers = const {}}) => _send(url, 'GET', headers: headers);
}
