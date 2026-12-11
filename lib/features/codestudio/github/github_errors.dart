import 'github_api.dart';
import 'github_auth_manager.dart';
import 'github_backup_plan.dart';
import 'github_danger.dart';
import 'github_http.dart';
import 'github_repos.dart';

/// One place that turns GitHub errors into plain sentences for the user. Never contains a token.
String describeGitHubError(Object e) {
  if (e is ReauthRequired) return e.message;
  if (e is RefreshTemporarilyFailed) return e.toString();
  if (e is OutcomeUnknown || e is RemoteChanged || e is RepoNotAccessible || e is ConfirmationRequired || e is OperationBlocked || e is BackupPlanError) return e.toString();
  if (e is GitHubNetworkException) return '${e.message} Check your internet and try again.';
  if (e is GitHubApiException) {
    if (e.isPermissionDenied) {
      final need = e.requiredPermissions;
      return 'GitHub says Fyleon is not allowed to do this${need == null ? '' : ' (needs: $need)'}. The repository may not be part of the Fyleon installation, or an organization owner restricts the app. Check github.com > Settings > Applications > Fyleon > Configure.';
    }
    if (e.status == 404) return 'Not found, or Fyleon has no access to it. ${e.message}';
    if (e.status == 429 || (e.status == 403 && e.message.toLowerCase().contains('rate limit'))) return 'GitHub says too many requests were made. Wait a minute and try again.';
    return e.message;
  }
  return 'Something went wrong. Please try again.';
}
