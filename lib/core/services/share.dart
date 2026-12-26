import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';
import 'package:share_plus/share_plus.dart'
    show ShareParams, SharePlus, ShareResult, ShareResultStatus, XFile;

import '../brand.dart';
import '../format.dart';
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

  /// Sends whoever takes an order in at the door what they have to know for that. See [doorText].
  static Future<bool> door(BuildContext context, Order order, ShopSettings shop) =>
      text(context, doorText(order, shop), subject: 'A bag from ${shop.name}');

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

/// What a neighbour, the guard or somebody at home has to know to take an order in: who comes and
/// when, the code, and what is left to pay. Neither what is in the bag nor what it cost, because
/// that is nobody else's business.
String doorText(Order order, ShopSettings shop) {
  final Order(:rider, :slot, :eta, :bill) = order;
  String first(String name) => name.trim().split(RegExp(r'\s+')).first;
  final who = rider == null ? 'A rider' : first(rider.name);
  final when = order.isScheduled && slot != null
      ? 'on ${dateLabel(slot.start, order.createdAt)}, between ${clockLabel(slot.start)} and '
            '${clockLabel(slot.end)}'
      : eta == null
      ? 'soon'
      : 'at about ${clockLabel(eta)}';
  final due = order.payStatus == PayStatus.due ? bill.payable : Money.zero;
  return [
    '$who from ${shop.name} brings a bag for ${first(order.customer.name)} $when.',
    if (order.deliveryCode case final code?) 'The code for the rider is $code.',
    if (!due.isPositive)
      'Nothing to pay.'
    else
      '$due is still to pay, ${order.payMethod == PayMethod.card ? 'by card' : 'cash or UPI'}.',
    if (order.changeToBring.isPositive) '$who has change for ${order.payWith}.',
    if (rider != null && rider.phone.isNotEmpty) '$who is on ${phoneLabel(rider.phone)}.',
  ].join(' ');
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
