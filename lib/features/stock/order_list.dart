import 'package:material_ui/material_ui.dart';

import '../../core/kit.dart';

/// Opens the list of what to buy.
void openOrderList(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push<void>(MaterialPageRoute(builder: (_) => const OrderListScreen())).ignore();

/// What to buy from the wholesaler.
class OrderListScreen extends StatelessWidget {
  const OrderListScreen({super.key});

  @override
  Widget build(BuildContext context) => const AppPage(title: 'Order list');
}
