import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';
import 'package:share_plus/share_plus.dart'
    show ShareParams, SharePlus, ShareResult, ShareResultStatus, XFile;

import '../brand.dart';
import '../format.dart';
import '../widgets/panel.dart' show OrderStatusLook;
import '../widgets/toast.dart';

/// Hands words and tables to another app through the phone's own share menu.
///
/// Each call says whether something was shared. Closing the menu counts as no. If the menu
/// cannot open, a toast says so, and words are copied instead.
///
/// ```dart
/// onPressed: () => Share.invite(context, code: me.referralCode, shop: shop)
/// ```
abstract final class Share {
  /// Replace it in tests to see what would have been shared.
  @visibleForTesting
  static Future<ShareResult> Function(ShareParams params) sender = SharePlus.instance.share;

  /// Asks a friend to join with this customer's referral [code].
  static Future<bool> invite(
    BuildContext context, {
    required String code,
    required ShopSettings shop,
  }) => text(
    context,
    inviteText(code: code, shop: shop),
    subject: 'An invitation to ${shop.name}',
  );

  /// Sends what is in an order and what it costs, for example to the person who will take
  /// it in.
  static Future<bool> order(BuildContext context, Order order, ShopSettings shop) =>
      text(context, orderText(order, shop), subject: 'Order ${order.number} from ${shop.name}');

  /// Shares any words. Pass the button's own [context], so the menu points at it on an iPad.
  static Future<bool> text(BuildContext context, String words, {String? subject}) => _send(
    context,
    (from) => ShareParams(text: words, subject: subject, sharePositionOrigin: from),
    failed: () async {
      await Clipboard.setData(ClipboardData(text: words));
      return 'The share menu did not open, so the text is copied. Paste it into any chat.';
    },
  );

  /// Shares a table as a file that Excel and Google Sheets open. The first of [rows] holds
  /// the headings, and [name] becomes the name of the file. See [csvText].
  static Future<bool> csv(
    BuildContext context, {
    required String name,
    required List<List<Object?>> rows,
  }) => _send(
    context,
    (from) => ShareParams(
      files: [
        XFile.fromData(
          // The mark in front tells Excel that ₹ and names in any script are Unicode.
          Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(csvText(rows))]),
          mimeType: 'text/csv',
        ),
      ],
      fileNameOverrides: ['${name.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-')}.csv'],
      subject: name,
      sharePositionOrigin: from,
    ),
    failed: () async => 'The file could not be shared. Please try again.',
  );

  static Future<bool> _send(
    BuildContext context,
    ShareParams Function(Rect? from) what, {
    required Future<String> Function() failed,
  }) async {
    final box = context.findRenderObject();
    final from = box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    try {
      final result = await sender(what(from));
      return result.status != ShareResultStatus.dismissed;
    } on Exception catch (e) {
      debugPrint('Could not share: $e');
      final words = await failed();
      if (context.mounted) {
        Toast.show(context, words, tone: Tone.warn, stay: const Duration(seconds: 5));
      }
      return false;
    }
  }
}

/// What a friend reads when a customer invites them.
String inviteText({required String code, required ShopSettings shop}) {
  final reward = shop.referralReward;
  return [
    'I get my medicines delivered by ${shop.name} with the $appName app.',
    if (reward.isPositive)
      'Sign up with my code $code and we both get $reward after your first delivery.'
    else
      'Sign up with my code $code.',
  ].join(' ');
}

/// An order in a few lines that read well in any chat.
String orderText(Order order, ShopSettings shop) {
  final bill = order.bill;
  final paid = order.status.isFailed
      ? ''
      : switch (order.payStatus) {
          PayStatus.due when bill.payable.isPositive => ', ${bill.payable} to pay',
          PayStatus.refunded => ', refunded',
          _ => ', paid',
        };
  return [
    'Order ${order.number} from ${shop.name}',
    '${order.status.labelFor(order)}. Placed ${fullDateLabel(order.createdAt)}, '
        '${clockLabel(order.createdAt)}.',
    '',
    for (final line in order.lines) '${line.qty} × ${line.name}, ${line.pack}',
    '',
    'Total ${bill.total}$paid',
    if (shop.phone.isNotEmpty) 'Questions? Call ${shop.name} on ${phoneLabel(shop.phone)}.',
  ].join('\n');
}

/// A table the way spreadsheets expect it. Amounts and dates become plain ones a sheet can
/// count with: `1249.50` and `2026-12-24 18:40`.
String csvText(List<List<Object?>> rows) =>
    [for (final row in rows) row.map(_cell).join(','), ''].join('\r\n');

String _cell(Object? value) {
  final text = switch (value) {
    null => '',
    num() => '$value',
    Money(:final major) => major.toStringAsFixed(2),
    DateTime() => value.toIso8601String().substring(0, 16).replaceFirst('T', ' '),
    // A sheet would run a name that starts like a formula.
    _ when '$value'.startsWith(RegExp(r'[=+\-@\t\r]')) => "'$value",
    _ => '$value',
  };
  return text.contains(RegExp('[",\r\n]')) ? '"${text.replaceAll('"', '""')}"' : text;
}
