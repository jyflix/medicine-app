import 'dart:convert';

import 'package:pharmacy_core/pharmacy_core.dart';

import 'pharmacy_server.dart';

/// The demo pharmacy behind a connection that can lose an answer.
final class LossyServer extends PharmacyServer {
  LossyServer(super.inner);

  /// Every sale and product as it was sent.
  final asked = <String>[];

  /// What happens to the next answers. After those, all is well.
  final faults = <AppFault>[];

  /// Like the real one, it knows what comes again and gives the first answer.
  final _answers = <String, Object?>{};

  @override
  Future<Object?> call(String method, [Json args = const {}]) async {
    if (!const {'counterSale', 'phoneOrder', 'saveProduct', 'addStock'}.contains(method)) {
      return inner.call(method, args);
    }
    final key = jsonEncode([method, args]);
    asked.add(key);
    final fault = faults.isEmpty ? null : faults.removeAt(0);
    // Offline means it never got there. Without an answer it did.
    if (fault?.code != 'offline') _answers[key] ??= await inner.call(method, args);
    if (fault != null) throw fault;
    return _answers[key];
  }
}
