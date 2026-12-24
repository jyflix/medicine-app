/// An amount of money, stored in minor units (paise, cents) so sums never drift.
///
/// `'${product.price}'` prints a formatted price such as `₹1,28,450.50`.
final class Money implements Comparable<Money> {
  const Money(this.minor);

  /// Builds an amount from major units: `Money.of(45.5)` is ₹45.50.
  factory Money.of(num major) => Money((major * 100).round());

  static const zero = Money(0);

  /// Currency shown everywhere. The app sets these from the shop's settings.
  static String symbol = '₹';

  final int minor;

  double get major => minor / 100;
  bool get isZero => minor == 0;
  bool get isPositive => minor > 0;
  bool get isNegative => minor < 0;

  Money operator +(Money other) => Money(minor + other.minor);
  Money operator -(Money other) => Money(minor - other.minor);
  Money operator -() => Money(-minor);
  Money operator *(num factor) => Money((minor * factor).round());
  bool operator <(Money other) => minor < other.minor;
  bool operator >(Money other) => minor > other.minor;
  bool operator <=(Money other) => minor <= other.minor;
  bool operator >=(Money other) => minor >= other.minor;

  /// This amount as a share of [total], from 0 to 1.
  double ratioOf(Money total) => total.minor == 0 ? 0 : minor / total.minor;

  Money clamp(Money low, Money high) => Money(minor.clamp(low.minor, high.minor));

  static Money min(Money a, Money b) => a.minor <= b.minor ? a : b;
  static Money max(Money a, Money b) => a.minor >= b.minor ? a : b;
  static Money sum(Iterable<Money> all) => Money(all.fold(0, (t, m) => t + m.minor));

  /// Formats with grouping. Rupees group as 1,28,450; other currencies as 128,450.
  /// Paise are dropped when zero unless [decimals] is true.
  String format({bool? decimals, bool plus = false}) {
    final abs = minor.abs();
    final showMinor = decimals ?? abs % 100 != 0;
    final whole = _group('${showMinor ? abs ~/ 100 : (abs / 100).round()}');
    final tail = showMinor ? '.${(abs % 100).toString().padLeft(2, '0')}' : '';
    final sign = minor < 0 ? '-' : (plus && minor > 0 ? '+' : '');
    return '$sign$symbol$whole$tail';
  }

  /// Short form for tiles and chart axes: ₹950, ₹12.4K, ₹3.2L.
  String get compact {
    final v = major.abs();
    final sign = minor < 0 ? '-' : '';
    String trim(double n) {
      final s = n.toStringAsFixed(n >= 100 ? 0 : 1);
      return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
    }

    if (symbol == '₹') {
      if (v >= 1e7) return '$sign$symbol${trim(v / 1e7)}Cr';
      if (v >= 1e5) return '$sign$symbol${trim(v / 1e5)}L';
    } else if (v >= 1e6) {
      return '$sign$symbol${trim(v / 1e6)}M';
    }
    if (v >= 1000) return '$sign$symbol${trim(v / 1000)}K';
    return '$sign$symbol${v.round()}';
  }

  static String _group(String digits) {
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
