import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillion/core/services/invoice.dart';
import 'package:pillion_core/pillion_core.dart';

import '../kit/services_test.dart';
import '../support/shots.dart';

void main() {
  testWidgets('invoices', (tester) async {
    await loadFonts();
    Future<void> paper(String name, Order order, [ShopSettings? shop]) => tester.runAsync(() async {
      final file = File('build/shots/services_invoice_$name.pdf');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(await invoiceBytes(order, shop ?? sampleShop));
    });
    await paper('usual', sampleOrder());
    await paper(
      'full',
      sampleOrder(
        lines: [
          sampleLine(
            'Metformin 500',
            pack: 'Strip of 20 tablets',
            qty: 3,
            price: 38,
            mrp: 45,
            needsRx: true,
          ),
          sampleLine(
            'Atorvastatin 10',
            pack: 'Strip of 15 tablets',
            qty: 2,
            price: 96.5,
            mrp: 112,
            needsRx: true,
            batches: [
              BatchUse(batchNo: 'AT1190', expiry: DateTime(2027, 2, 28), qty: 1),
              BatchUse(batchNo: 'AT1204', expiry: DateTime(2028, 9, 30), qty: 1),
            ],
          ),
          sampleLine(
            'ORS sachet, orange',
            pack: 'Box of 4 sachets of 21.8 g',
            qty: 2,
            price: 84,
            gst: 0,
          ),
          sampleLine(
            'Digital blood pressure monitor with a wide cuff and memory for two people',
            pack: 'Box of 1',
            price: 1899,
            mrp: 2450,
            gst: 18,
          ),
          sampleLine(
            'Sunscreen SPF 50, unscented',
            pack: 'Tube of 80 g',
            price: 445,
            mrp: 499,
            gst: 18,
          ),
        ],
        coupon: 'WELCOME20',
        couponOff: 100,
        points: 40,
        delivery: 0,
        express: 15,
        tip: 20,
        wallet: 250,
      ),
    );
    await paper('to_pay', sampleOrder(paid: PayStatus.due, status: OrderStatus.packed));
    await paper('counter', sampleOrder(channel: OrderChannel.counter, method: PayMethod.cash));
    await paper(
      'long',
      sampleOrder(
        lines: [
          for (var i = 1; i <= 46; i++)
            sampleLine(
              'Medicine number $i',
              qty: i % 4 + 1,
              price: 20.0 + i * 3.35,
              gst: const [0, 5, 18][i % 3],
            ),
        ],
      ),
    );
    await paper(
      'cancelled',
      sampleOrder(
        status: OrderStatus.cancelled,
        paid: PayStatus.refunded,
        wallet: 100,
        refunded: Money.of(321),
      ),
      sampleShop.copyWith(gstin: ''),
    );
  });
}
