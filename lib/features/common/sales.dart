import 'package:pharmacy_core/pharmacy_core.dart';

/// What an order counts for. Every figure about sales follows from these two, so that the
/// shopkeeper and the owner see the same amounts.
extension OrderSale on Order {
  /// Not when it was cancelled, brought back or undone, and not when all of the money went
  /// back: then nothing was bought.
  bool get isSale => !status.isFailed && payStatus != PayStatus.refunded;

  /// The bill with delivery and GST, less the tip, which is the rider's, and less refunds.
  Money get sale => isSale ? Money.max(bill.total - bill.tip - refunded, Money.zero) : Money.zero;
}

/// Whether the days from [from] on say something about later ones. They do not when the
/// [first] order ever came in after they had begun: that would only show that the pharmacy
/// is new.
bool covers(DateTime? first, DateTime from) => first != null && first.isBefore(from);
