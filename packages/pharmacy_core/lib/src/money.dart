/// An amount of money, stored in minor units (paise, cents) so sums never drift.
///
/// `'${product.price}'` prints a formatted price such as `₹1,28,450.50`.
final class Money implements Comparable<Money> {
  const Money(this.minor);

  /// Builds an amount from major units: `Money.of(45.5)` is ₹45.50.
  factory Money.of(num major) => Money((major * 100).round());

  static const zero = Money(0);

  /// The currency sign in front of every amount. The app sets it from the shop's settings. It also
  /// decides how digits are grouped.
  static String symbol = '₹';

  /// The amount in minor units: 4550 for ₹45.50.
  final int minor;

  /// The amount in whole units, 45.5 for ₹45.50. For charts and steps, never to add up.
  double get major => minor / 100;
  bool get isZero => minor == 0;
  bool get isPositive => minor > 0;
  bool get isNegative => minor < 0;

  Money operator +(Money other) => Money(minor + other.minor);
  Money operator -(Money other) => Money(minor - other.minor);
  Money operator -() => Money(-minor);

  /// Rounded to the nearest minor unit.
  Money operator *(num factor) => Money((minor * factor).round());
  bool operator <(Money other) => minor < other.minor;
  bool operator >(Money other) => minor > other.minor;
  bool operator <=(Money other) => minor <= other.minor;
  bool operator >=(Money other) => minor >= other.minor;

  /// The nearest whole unit. Half of one goes up.
  Money round() => Money((minor / 100).round() * 100);

  /// Down to a whole unit.
  Money floor() => Money((minor / 100).floor() * 100);

  /// Up to a whole unit.
  Money ceil() => Money((minor / 100).ceil() * 100);

  /// This amount as a share of [total], from 0 to 1.
  double ratioOf(Money total) => total.minor == 0 ? 0 : minor / total.minor;

  Money clamp(Money low, Money high) => Money(minor.clamp(low.minor, high.minor));

  static Money min(Money a, Money b) => a.minor <= b.minor ? a : b;
  static Money max(Money a, Money b) => a.minor >= b.minor ? a : b;
  static Money sum(Iterable<Money> all) => Money(all.fold(0, (t, m) => t + m.minor));

  /// Formats with grouping. Rupees group as 1,28,450; other currencies as 128,450.
  ///
  /// Paise are left out when there are none. With [decimals] true they always show, and with false
  /// the amount is rounded. [plus] puts a plus sign in front of what is above zero.
  String format({bool? decimals, bool plus = false}) {
    final abs = minor.abs();
    final showMinor = decimals ?? abs % 100 != 0;
    final whole = group(showMinor ? abs ~/ 100 : (abs / 100).round());
    final tail = showMinor ? '.${(abs % 100).toString().padLeft(2, '0')}' : '';
    // 40 paise shown without decimals is ₹0, not -₹0.
    final nothing = !showMinor && whole == '0';
    final sign = nothing ? '' : (minor < 0 ? '-' : (plus && minor > 0 ? '+' : ''));
    return '$sign$symbol$whole$tail';
  }

  /// Short form for tiles and chart axes: ₹950, ₹12.4K, ₹3.2L.
  String get compact {
    final v = major.abs();
    // Each unit starts where the one below would round up into it, so ₹99,960 reads
    // ₹1L and not ₹100K.
    final units = symbol == '₹'
        ? const [(9995000, 1e7, 'Cr'), (99950, 1e5, 'L'), (999.5, 1e3, 'K')]
        : const [(999500, 1e6, 'M'), (999.5, 1e3, 'K')];
    for (final (from, size, suffix) in units) {
      if (v < from) continue;
      final n = v / size;
      var text = n.toStringAsFixed(n >= 100 ? 0 : 1);
      if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
      return '${minor < 0 ? '-' : ''}$symbol$text$suffix';
    }
    return format(decimals: false);
  }

  /// "1,28,450" or "128,450", for numbers next to amounts.
  static String group(int n) {
    if (n < 0) return '-${group(-n)}';
    final digits = '$n';
    if (digits.length <= 3) return digits;
    final last3 = digits.substring(digits.length - 3);
    var head = digits.substring(0, digits.length - 3);
    final size = symbol == '₹' ? 2 : 3;
    final parts = <String>[];
    while (head.length > size) {
      parts.insert(0, head.substring(head.length - size));
      head = head.substring(0, head.length - size);
    }
    parts.insert(0, head);
    return '${parts.join(',')},$last3';
  }

  @override
  int compareTo(Money other) => minor.compareTo(other.minor);

  @override
  bool operator ==(Object other) => other is Money && other.minor == minor;

  @override
  int get hashCode => minor.hashCode;

  @override
  String toString() => format();
}
