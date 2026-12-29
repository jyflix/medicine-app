import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// How large the letters of the app are, compared with the design.
///
/// One factor for everything would make headings huge long before small words are easy to read.
/// So what is read, up to 16 pixels, follows the whole [factor], and headings and big numbers,
/// which are large already, follow only a part of it. When letters get smaller, the small ones
/// follow only a part, so that they stay readable. Pages keep their shape either way.
@immutable
class Letters extends TextScaler {
  const Letters(this.factor);

  /// What comes of the text size of the [phone] and the [choice] in the settings of the app.
  ///
  /// The choice makes letters at most [_most] times as large. Somebody whose phone is set larger
  /// than that keeps that size, up to the largest one that the pages have room for.
  factory Letters.of(TextScaler phone, double choice) {
    final own = (phone.scale(16) / 16).clamp(0.88, 1.6);
    final wanted = own * choice.clamp(choices.first.$1, choices.last.$1);
    return Letters(wanted.clamp(math.min(own, 0.9), math.max(own, _most)));
  }

  /// What the settings offer.
  static const choices = [
    (0.92, 'Small'),
    (1.0, 'Normal'),
    (1.1, 'Large'),
    (1.2, 'Larger'),
    (1.3, 'Largest'),
  ];

  static const _most = 1.4;

  final double factor;

  @override
  double get textScaleFactor => factor;

  @override
  double scale(double fontSize) {
    final part = factor >= 1
        ? (1 - (fontSize - 16) * 0.0325).clamp(0.35, 1.0)
        : (1 - (16 - fontSize) * 0.11).clamp(0.5, 1.0);
    return fontSize * (1 + (factor - 1) * part);
  }

  @override
  bool operator ==(Object other) => other is Letters && other.factor == factor;

  @override
  int get hashCode => factor.hashCode;

  @override
  String toString() => 'letters x $factor';
}
