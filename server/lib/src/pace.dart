/// Keeps a long piece of work from making everybody else wait.
final class Pace {
  static const _atOnce = Duration(milliseconds: 10);

  final _busy = Stopwatch()..start();

  /// Whether the work has gone on for long enough without a break.
  bool get isBreakDue => _busy.elapsed >= _atOnce;

  /// Gives everybody else their turn.
  Future<void> rest() async {
    await Future<void>.delayed(Duration.zero);
    _busy.reset();
  }
}
