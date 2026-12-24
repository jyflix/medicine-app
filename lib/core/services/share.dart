import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pillion_core/pillion_core.dart';
import 'package:share_plus/share_plus.dart'
    show ShareParams, SharePlus, ShareResult, ShareResultStatus;

import '../format.dart';
import '../widgets/toast.dart';

/// Hands words to another app through the phone's own share menu.
///
/// Each call says whether something was shared. Closing the menu counts as no. If the menu
/// cannot open, the words are copied and a toast says so.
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
  static Future<bool> text(BuildContext context, String words, {String? subject}) async {
    final box = context.findRenderObject();
    try {
      final result = await sender(
        ShareParams(
          text: words,
          subject: subject,
          sharePositionOrigin: box is RenderBox && box.hasSize
              ? box.localToGlobal(Offset.zero) & box.size
              : null,
        ),
      );
      return result.status != ShareResultStatus.dismissed;
    } on Exception catch (e) {
      debugPrint('Could not share: $e');
      await Clipboard.setData(ClipboardData(text: words));
      if (context.mounted) {
        Toast.show(
          context,
          'The share menu did not open, so the text is copied. Paste it into any chat.',
          tone: Tone.warn,
          icon: Icons.content_copy_rounded,
        );
      }
      return false;
    }
  }
}

/// What a friend reads when a customer invites them.
String inviteText({required String code, required ShopSettings shop}) {
  final reward = shop.referralReward;
  return [
    'I get my medicines delivered by ${shop.name} with the Pillion app.',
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
    '${order.status.label}. Placed ${fullDateLabel(order.createdAt)}, '
        '${clockLabel(order.createdAt)}.',
    '',
    for (final line in order.lines) '${line.qty} × ${line.name}, ${line.pack}',
    '',
    'Total ${bill.total}$paid',
    if (shop.phone.isNotEmpty) 'Questions? Call ${shop.name} on ${phoneLabel(shop.phone)}.',
  ].join('\n');
}
