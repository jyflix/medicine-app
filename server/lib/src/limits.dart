import 'dart:io';
import 'dart:math';

/// Someone has to wait before they may try again.
final class SlowDown implements Exception {
  const SlowDown(this.wait, [this.message = 'That was a lot at once. Please try again shortly.']);

  /// Says how long, such as "Please wait 2 minutes and try again."
  SlowDown.afterGuesses(this.wait)
    : message = 'Too many tries. Please wait ${_inWords(wait)} and try again.';

  /// How long it takes until another try can work.
  final Duration wait;

  /// What to say to the person who uses the app.
  final String message;

  /// Whole seconds, rounded up so that waiting this long is always enough.
  int get seconds => _secondsIn(wait);

  static int _secondsIn(Duration wait) => (wait.inMilliseconds / 1000).ceil();

  static String _inWords(Duration wait) {
    final seconds = _secondsIn(wait);
    if (seconds < 90) return seconds == 1 ? '1 second' : '$seconds seconds';
    return '${(seconds / 60).ceil()} minutes';
  }
}

/// Something remembered for each key, such as an address or a session, that can be forgotten
/// again once it no longer matters.
abstract base class _Memory<T> {
  _Memory(this._now);

  final DateTime Function() _now;
  final _all = <String, T>{};
  int _crowded = 10000;

  bool _matters(T value, DateTime now);

  void _remember(String key, T value) {
    // Looking through everything each time would be slow under attack, just when it matters.
    if (_all.length >= _crowded) {
      tidy();
      _crowded = max(10000, _all.length * 2);
    }
    _all[key] = value;
  }

  /// Forgets every key that does not matter any more.
  void tidy() {
    final now = _now();
    _all.removeWhere((_, value) => !_matters(value, now));
  }
}

/// Lets each key do [burst] things at once, and after that one more every [every].
///
/// All it remembers is when a key will have its whole allowance back.
final class Allowance extends _Memory<DateTime> {
  Allowance(super.now, {required this.burst, required this.every});

  final int burst;
  final Duration every;

  @override
  bool _matters(DateTime whole, DateTime now) => whole.isAfter(now);

  /// Uses up one for [key], or throws [SlowDown] when none are left.
  void take(String key) {
    final now = _now();
    final whole = _all[key];
    final next = (whole == null || whole.isBefore(now) ? now : whole).add(every);
    final short = next.difference(now) - every * burst;
    if (short > Duration.zero) throw SlowDown(short);
    _remember(key, next);
  }
}

/// How often a key was tried, when the last time was, and when the next may be.
typedef _Tries = ({int count, DateTime last, DateTime next});

/// Makes guessing at passwords slow. After [free] wrong tries each further one doubles the
/// wait, from two seconds up to a quarter of an hour.
final class Guesses extends _Memory<_Tries> {
  Guesses(super.now, {required this.free});

  final int free;

  static const _first = Duration(seconds: 2);
  static const _longest = Duration(minutes: 15);

  /// A key that has been quiet for this long starts again from nothing.
  static const _quiet = Duration(hours: 1);

  @override
  bool _matters(_Tries tries, DateTime now) => now.difference(tries.last) < _quiet;

  /// Counts a try for [key], or throws [SlowDown] when it comes too early.
  ///
  /// It counts as wrong until [clear] or [takeBack] says otherwise. Counting only after the
  /// password was checked would let a thousand through at the same moment.
  void start(String key) {
    final now = _now();
    var was = _all[key];
    if (was != null && !_matters(was, now)) was = null;
    if (was != null && now.isBefore(was.next)) {
      throw SlowDown.afterGuesses(was.next.difference(now));
    }
    final count = (was?.count ?? 0) + 1;
    _remember(key, (count: count, last: now, next: now.add(_waitAfter(count))));
  }

  Duration _waitAfter(int count) {
    if (count <= free) return Duration.zero;
    final wait = _first * (1 << min(count - free - 1, 20));
    return wait < _longest ? wait : _longest;
  }

  /// Forgets every try for [key], because the right password was given.
  void clear(String key) => _all.remove(key);

  /// Forgets only the last try for [key]. Others may still be guessing from the same address.
  void takeBack(String key) {
    final was = _all[key];
    if (was == null) return;
    _all[key] = (count: was.count - 1, last: was.last, next: _now());
  }
}

/// Lets each key be wrong [most] times within [span]. After that it has to wait until the first
/// of those times is that long ago.
final class Mistakes extends _Memory<List<DateTime>> {
  Mistakes(super.now, {required this.most, required this.span});

  final int most;
  final Duration span;

  @override
  bool _matters(List<DateTime> times, DateTime now) => now.difference(times.last) < span;

  /// Throws [SlowDown] when [key] was wrong too often lately.
  void check(String key) {
    final times = _all[key];
    if (times == null || times.length < most) return;
    final wait = span - _now().difference(times.first);
    if (wait > Duration.zero) throw SlowDown.afterGuesses(wait);
  }

  /// Notes that [key] was wrong just now.
  void add(String key) {
    final times = [...?_all[key], _now()];
    // Only the latest ones count.
    _remember(key, times.sublist(max(0, times.length - most)));
  }
}

/// Every limit the server keeps. They are generous: nobody using the app should meet one.
final class Limits {
  Limits(DateTime Function() now)
    : accounts = Guesses(now, free: 5),
      // Whole households and mobile networks can share one address, so it gets more tries.
      addresses = Guesses(now, free: 30),
      signUps = Allowance(now, burst: 20, every: const Duration(minutes: 3)),
      calls = Allowance(now, burst: 120, every: const Duration(milliseconds: 250)),
      moves = Allowance(now, burst: 30, every: const Duration(milliseconds: 500)),
      passwords = Allowance(now, burst: 20, every: const Duration(minutes: 1)),
      // There are only nine thousand codes, so without this a phone could try them all.
      codes = Mistakes(now, most: 5, span: const Duration(minutes: 15)),
      uploads = Allowance(now, burst: 30, every: const Duration(minutes: 1)),
      views = Allowance(now, burst: 300, every: const Duration(milliseconds: 100)),
      connects = Allowance(now, burst: 60, every: const Duration(milliseconds: 500));

  /// Sign-ins by phone number or email address, whether or not anyone has it.
  final Guesses accounts;

  /// Sign-ins by network address.
  final Guesses addresses;

  /// New accounts by network address.
  final Allowance signUps;

  /// Calls by session.
  final Allowance calls;

  /// Rider positions by session. Counted apart so that a trip never uses up the other calls.
  final Allowance moves;

  /// Calls that check or set a password, by person. Each takes up a processor for a moment.
  final Allowance passwords;

  /// Wrong pickup and door codes, by person and order.
  final Mistakes codes;

  /// Photos sent, by person.
  final Allowance uploads;

  /// Photos fetched, by session.
  final Allowance views;

  /// Live connections opened, by network address.
  final Allowance connects;

  /// Forgets everybody whom no limit concerns any more. It is enough to do this once an hour.
  void tidy() {
    final all = <_Memory<Object>>[
      accounts,
      addresses,
      signUps,
      calls,
      moves,
      passwords,
      codes,
      uploads,
      views,
      connects,
    ];
    for (final memory in all) {
      memory.tidy();
    }
  }
}

/// The network address to count a caller under.
///
/// One home has 2^64 IPv6 addresses to itself, so only the network half of those counts.
String networkOf(InternetAddress address) {
  final raw = address.rawAddress;
  if (raw.length == 4) return address.address;
  final isWrappedV4 = raw.take(10).every((b) => b == 0) && raw[10] == 0xff && raw[11] == 0xff;
  if (isWrappedV4) return raw.skip(12).join('.');
  return [for (final b in raw.take(8)) b.toRadixString(16).padLeft(2, '0')].join();
}
