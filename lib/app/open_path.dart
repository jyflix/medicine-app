import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Finds the way to a page from outside the pages, for news and links.
extension OpenPath on GoRouter {
  /// What lies over the page on show without being a page of the router: a sheet, or a page that
  /// was opened by hand. Null when there is nothing.
  Route<Object?>? get cover {
    Route<Object?>? top;
    routerDelegate.navigatorKey.currentState?.popUntil((route) {
      top = route;
      return true;
    });
    return top?.settings is Page ? null : top;
  }

  /// Goes to [path] from wherever the person is, for links that may lead to anything, such as
  /// those in notices.
  ///
  /// A page opens on top, so going back returns to where they were. A tab is gone to instead:
  /// the tabs are at the bottom of everything, and a second set of them on top would be a maze.
  /// Whatever lies over it is closed first. If that has unsaved changes it asks, and may stay.
  Future<void> openPath(String path) async {
    final isHere = state.uri.path == path;
    final leads = configuration.findMatch(Uri.parse(path)).matches.lastOrNull;
    if (!isHere && leads is! ShellRouteMatch) return push<void>(path).ignore();
    for (var top = cover; top != null; top = cover) {
      if (!await _close(top)) return;
    }
    if (!isHere) go(path);
  }

  /// Closes [route]. False when it asked about unsaved changes and somebody wants to keep them.
  Future<bool> _close(Route<Object?> route) async {
    final pages = route.navigator!;
    if (route.popDisposition != RoutePopDisposition.doNotPop) {
      pages.pop();
      return true;
    }
    await pages.maybePop();
    final question = cover;
    if (question == route) return false;
    await question?.popped;
    // Whoever asked acts on the answer only after this.
    await Future<void>.delayed(Duration.zero);
    return !route.isActive;
  }
}
