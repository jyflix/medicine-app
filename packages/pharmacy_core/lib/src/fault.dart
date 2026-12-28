/// Why something did not work, mostly because a rule said no. [message] is written for the person
/// who uses the app.
final class AppFault implements Exception {
  const AppFault(this.code, this.message);

  const AppFault.denied([this.message = 'You do not have access to do that.']) : code = 'denied';
  const AppFault.notFound([this.message = 'That is no longer available.']) : code = 'not-found';
  const AppFault.signedOut([this.message = 'Please sign in again.']) : code = 'signed-out';
  const AppFault.blocked([this.message = 'This account is blocked. Please contact the pharmacy.'])
    : code = 'blocked';
  const AppFault.offline([this.message = 'No connection. Check your internet and try again.'])
    : code = 'offline';

  /// Stable, for code to branch on: `price-changed`, `out-of-stock`, `needs-rx`…
  final String code;
  final String message;

  @override
  String toString() => message;
}
