import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/secret_store.dart';
import '../../../core/storage/prefs.dart';
import 'github_auth.dart';
import 'github_http.dart';

final secretStoreProvider = Provider<SecretStore>((ref) => PlatformSecretStore());
final githubHttpProvider = Provider<GitHubHttp>((ref) => IoGitHubHttp());

/// Replaceable in tests (client id and the device-flow client with instant waiting).
final githubClientIdLoaderProvider = Provider<Future<String> Function()>((ref) => loadGitHubClientId);
final deviceFlowFactoryProvider = Provider<DeviceFlowClient Function(String)>((ref) => (id) => DeviceFlowClient(id, ref.read(githubHttpProvider)));

enum GitHubStatus { disconnected, connecting, connected, expired }

class GitHubState {
  const GitHubState({this.status = GitHubStatus.disconnected, this.login = '', this.scopes = const [], this.code, this.message, this.busy = false});

  final GitHubStatus status;
  final String login;
  final List<String> scopes;

  /// While connecting: the code the user types on github.com.
  final DeviceCode? code;

  /// Last plain-language message (never contains a token).
  final String? message;
  final bool busy;

  GitHubState copyWith({GitHubStatus? status, String? login, List<String>? scopes, DeviceCode? code, bool clearCode = false, String? message, bool clearMessage = false, bool? busy}) => GitHubState(
        status: status ?? this.status,
        login: login ?? this.login,
        scopes: scopes ?? this.scopes,
        code: clearCode ? null : (code ?? this.code),
        message: clearMessage ? null : (message ?? this.message),
        busy: busy ?? this.busy,
      );
}

/// GitHub connection of Code Studio. At app start it only reads LOCAL data (no network). The network is used only when the
/// user taps Connect / Check, and only for github.com and api.github.com.
class GitHubConnection extends Notifier<GitHubState> {
  static const _loginKey = 'github_login';
  static const _scopesKey = 'github_scopes';
  int _generation = 0;

  @override
  GitHubState build() {
    final prefs = ref.read(sharedPrefsProvider);
    final login = prefs.getString(_loginKey) ?? '';
    if (login.isEmpty) return const GitHubState();
    return GitHubState(status: GitHubStatus.connected, login: login, scopes: prefs.getStringList(_scopesKey) ?? const []);
  }

  Future<void> _clearLocal() async {
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.remove(_loginKey);
    await prefs.remove(_scopesKey);
    await deleteGitHubToken(ref.read(secretStoreProvider));
  }

  Future<void> connect(GitHubAccess access) async {
    final gen = ++_generation;
    final http = ref.read(githubHttpProvider);
    final store = ref.read(secretStoreProvider);
    state = const GitHubState(status: GitHubStatus.connecting, busy: true);
    String token = '';
    try {
      final clientId = await ref.read(githubClientIdLoaderProvider)();
      final flow = ref.read(deviceFlowFactoryProvider)(clientId);
      final code = await flow.requestCode(access.scopes);
      if (gen != _generation) return;
      state = state.copyWith(code: code);
      token = await flow.waitForToken(code, cancelled: () => gen != _generation);
      final user = await fetchGitHubUser(http, token);
      await saveGitHubToken(store, token);
      final prefs = ref.read(sharedPrefsProvider);
      await prefs.setString(_loginKey, user.login);
      await prefs.setStringList(_scopesKey, user.scopes);
      if (gen != _generation) return;
      state = GitHubState(status: GitHubStatus.connected, login: user.login, scopes: user.scopes);
    } on GitHubAuthException catch (e) {
      if (gen == _generation) state = GitHubState(message: redactSecrets(e.message, secrets: [token]));
    } catch (_) {
      if (gen == _generation) state = const GitHubState(message: 'Could not reach GitHub. Check your internet and try again.');
    }
  }

  /// Stops waiting for the user on github.com.
  void cancel() {
    _generation++;
    state = const GitHubState();
  }

  /// Asks GitHub whether the saved token still works (network, only when the user taps).
  Future<void> verify() async {
    final gen = ++_generation;
    final store = ref.read(secretStoreProvider);
    state = state.copyWith(busy: true, clearMessage: true);
    final token = await readGitHubToken(store);
    if (token == null) {
      await _clearLocal();
      state = const GitHubState(status: GitHubStatus.expired, message: 'The saved login is missing. Please connect again.');
      return;
    }
    try {
      final user = await fetchGitHubUser(ref.read(githubHttpProvider), token);
      if (gen != _generation) return;
      final prefs = ref.read(sharedPrefsProvider);
      await prefs.setString(_loginKey, user.login);
      await prefs.setStringList(_scopesKey, user.scopes);
      state = GitHubState(status: GitHubStatus.connected, login: user.login, scopes: user.scopes, message: 'Connection works.');
    } on GitHubTokenInvalid {
      await _clearLocal();
      state = const GitHubState(status: GitHubStatus.expired, message: 'GitHub says this login is no longer valid (expired or revoked). Please connect again.');
    } on GitHubAuthException catch (e) {
      state = state.copyWith(busy: false, message: redactSecrets(e.message, secrets: [token]));
    } catch (_) {
      state = state.copyWith(busy: false, message: 'Could not reach GitHub. Your login is kept; try again later.');
    }
  }

  /// Removes the token from this device. (Fully revoking it on GitHub is done on github.com, see the screen.)
  Future<void> disconnect() async {
    _generation++;
    await _clearLocal();
    state = const GitHubState(message: 'Disconnected. The login was removed from this device.');
  }
}

final githubConnectionProvider = NotifierProvider<GitHubConnection, GitHubState>(GitHubConnection.new);
