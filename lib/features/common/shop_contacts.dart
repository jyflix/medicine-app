import 'package:material_ui/material_ui.dart';
import 'package:pharmacy_core/pharmacy_core.dart';

import '../../core/format.dart';
import '../../core/kit.dart';

/// Every way to reach the pharmacy. [withCall] is false where a button does that.
class ShopContacts extends StatelessWidget {
  const ShopContacts(this.shop, {super.key, this.withCall = true});

  final ShopSettings shop;
  final bool withCall;

  @override
  Widget build(BuildContext context) {
    final rows = [
      if (withCall)
        PanelRow(
          title: 'Call',
          subtitle: phoneLabel(shop.phone),
          icon: Icons.call_rounded,
          onTap: () => Launch.call(context, shop.phone),
        ),
      if (shop.whatsapp.isNotEmpty)
        PanelRow(
          title: 'WhatsApp',
          subtitle: phoneLabel(shop.whatsapp),
          icon: Icons.chat_rounded,
          onTap: () => Launch.whatsapp(context, shop.whatsapp),
        ),
      if (shop.email.isNotEmpty)
        PanelRow(
          title: 'Email',
          subtitle: shop.email,
          icon: Icons.mail_rounded,
          onTap: () => Launch.email(context, shop.email),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('Ask ${shop.name}'),
        const SizedBox(height: Gap.m),
        PanelGroup(children: rows),
      ],
    );
  }
}
