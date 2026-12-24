import 'package:go_router/go_router.dart';

extension OpenPath on GoRouter {
  /// Goes to [path] from wherever the person is, for links that may lead to anything, such as
  /// those in notices.
  ///
  /// A page opens on top, so going back returns to where they were. A tab is gone to instead:
  /// the tabs are at the bottom of everything, and a second set of them on top would be a maze.
  void openPath(String path) {
    final leads = configuration.findMatch(Uri.parse(path)).matches.lastOrNull;
    leads is ShellRouteMatch ? go(path) : push<void>(path).ignore();
  }
}
