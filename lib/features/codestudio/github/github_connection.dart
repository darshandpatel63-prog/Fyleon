import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/secret_store.dart';
import '../../../core/storage/prefs.dart';
import '../forge/forge_actions.dart' show ForgeGitHub;
import 'github_api.dart';
import 'github_forge_bridge.dart';
import 'github_auth.dart';
import 'github_auth_manager.dart';
import 'github_credentials.dart';
import 'github_http.dart';
import 'github_repos.dart';

final secretStoreProvider = Provider<SecretStore>((ref) => PlatformSecretStore());
final githubHttpProvider = Provider<GitHubHttp>((ref) => IoGitHubHttp());

/// Replaceable in tests (public config and the device-flow client with instant waiting).
final githubConfigLoaderProvider = Provider<Future<GitHubConfig> Function()>((ref) => loadGitHubConfig);
final deviceFlowFactoryProvider = Provider<DeviceFlowClient Function(String)>((ref) => (id) => DeviceFlowClient(id, ref.read(githubHttpProvider)));

final credentialVaultProvider = Provider<CredentialVault>((ref) => CredentialVault(ref.read(secretStoreProvider)));

final githubAuthManagerProvider = Provider<GitHubAuthManager>((ref) => GitHubAuthManager(
      vault: ref.read(credentialVaultProvider),
      http: ref.read(githubHttpProvider),
      clientId: () async => (await ref.read(githubConfigLoaderProvider)()).clientId,
    ));

/// The one door to api.github.com for every Code Studio feature (repositories, Actions, pull requests ...).
final githubApiProvider = Provider<GitHubApi>((ref) => GitHubApi(ref.read(githubAuthManagerProvider), ref.read(githubHttpProvider)));

final githubReposProvider = Provider<GitHubRepos>((ref) => GitHubRepos(ref.read(githubApiProvider)));

/// The GitHub side of Forge workflows. It checks "connected" at run time; local steps never use it.
final forgeGitHubProvider = Provider<ForgeGitHub>((ref) => GitHubForgeBridge(ref.read(githubApiProvider), isConnected: () => ref.read(githubConnectionProvider).connected));

enum GitHubStatus { disconnected, connecting, connected, needsReconnect }

class GitHubState {
  const GitHubState({this.status = GitHubStatus.disconnected, this.login = '', this.installations = const [], this.code, this.message, this.busy = false, this.checkedInstallations = false});

  final GitHubStatus status;
  final String login;

  /// Where the Fyleon GitHub App is installed (and with which repository access).
  final List<GitHubInstallation> installations;

  /// false until the installations were read from GitHub at least once in this session.
  final bool checkedInstallations;
  final DeviceCode? code;
  final String? message;
  final bool busy;

  bool get connected => status == GitHubStatus.connected;

  GitHubState copyWith({GitHubStatus? status, String? login, List<GitHubInstallation>? installations, bool? checkedInstallations, DeviceCode? code, String? message, bool clearMessage = false, bool? busy}) => GitHubState(
        status: status ?? this.status,
        login: login ?? this.login,
        installations: installations ?? this.installations,
        checkedInstallations: checkedInstallations ?? this.checkedInstallations,
        code: code ?? this.code,
        message: clearMessage ? null : (message ?? this.message),
        busy: busy ?? this.busy,
      );
}

/// GitHub connection of Code Studio. At app start it only reads LOCAL data (no network). The network is used only when the
/// user taps Connect / Check or a feature needs GitHub, and only for github.com and api.github.com.
class GitHubConnection extends Notifier<GitHubState> {
  static const _loginKey = 'github_login';
  int _generation = 0;

  @override
  GitHubState build() {
    final login = ref.read(sharedPrefsProvider).getString(_loginKey) ?? '';
    return login.isEmpty ? const GitHubState() : GitHubState(status: GitHubStatus.connected, login: login);
  }

  Future<void> _forgetLocal() async {
    await ref.read(sharedPrefsProvider).remove(_loginKey);
    await ref.read(credentialVaultProvider).clear();
  }

  Future<void> connect() async {
    final gen = ++_generation;
    state = const GitHubState(status: GitHubStatus.connecting, busy: true);
    try {
      final config = await ref.read(githubConfigLoaderProvider)();
      final flow = ref.read(deviceFlowFactoryProvider)(config.clientId);
      final code = await flow.requestCode();
      if (gen != _generation) return;
      state = state.copyWith(code: code);
      final grant = await flow.waitForToken(code, cancelled: () => gen != _generation);
      if (gen != _generation) return;
      await ref.read(credentialVaultProvider).save(GitHubCredentials.fromGrant(grant, DateTime.now()));
      final api = ref.read(githubApiProvider);
      final user = await fetchUser(api);
      await ref.read(sharedPrefsProvider).setString(_loginKey, user.login);
      final installs = await fetchInstallations(api);
      if (gen != _generation) return;
      state = GitHubState(
        status: GitHubStatus.connected,
        login: user.login,
        installations: installs,
        checkedInstallations: true,
        message: installs.isEmpty ? 'Connected. Now install Fyleon on GitHub and choose which repositories it may use.' : null,
      );
    } on GitHubAuthException catch (e) {
      if (gen == _generation) state = GitHubState(message: e.message);
    } on ReauthRequired catch (e) {
      if (gen == _generation) state = GitHubState(message: e.message);
    } catch (_) {
      if (gen == _generation) state = const GitHubState(message: 'Could not finish the connection. Check your internet and try again.');
    }
  }

  /// Stops waiting for the user on github.com.
  void cancel() {
    _generation++;
    state = const GitHubState();
  }

  /// Reads the account and where the app is installed. Renews the login silently when needed (network, only on user action).
  Future<void> verify() async {
    final gen = ++_generation;
    state = state.copyWith(busy: true, clearMessage: true);
    try {
      final api = ref.read(githubApiProvider);
      final user = await fetchUser(api);
      final installs = await fetchInstallations(api);
      if (gen != _generation) return;
      await ref.read(sharedPrefsProvider).setString(_loginKey, user.login);
      state = GitHubState(
        status: GitHubStatus.connected,
        login: user.login,
        installations: installs,
        checkedInstallations: true,
        message: installs.isEmpty ? 'The connection works, but Fyleon is not installed on any account yet.' : 'Connection works.',
      );
    } on ReauthRequired catch (e) {
      await ref.read(sharedPrefsProvider).remove(_loginKey);
      state = GitHubState(status: GitHubStatus.needsReconnect, message: e.message);
    } on RefreshTemporarilyFailed catch (e) {
      state = state.copyWith(busy: false, message: e.toString());
    } on GitHubApiException catch (e) {
      state = state.copyWith(busy: false, message: e.message);
    } on GitHubNetworkException catch (e) {
      state = state.copyWith(busy: false, message: '${e.message} Your login is kept; try again later.');
    } catch (_) {
      state = state.copyWith(busy: false, message: 'Could not check the connection.');
    }
  }

  /// Removes the login from this device. (Fully removing the app from the account is done on github.com, see the screen.)
  Future<void> disconnect() async {
    _generation++;
    await _forgetLocal();
    state = const GitHubState(message: 'Disconnected. The login was removed from this device.');
  }
}

final githubConnectionProvider = NotifierProvider<GitHubConnection, GitHubState>(GitHubConnection.new);
