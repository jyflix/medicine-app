import 'package:material_ui/material_ui.dart';

import '../../../core/kit.dart';

/// A real pharmacy with its name on the sign. Its shutter goes up when it comes into view.
class OpeningShop extends StatefulWidget {
  const OpeningShop({super.key, required this.name, this.height = 200});

  final String name;
  final double height;

  @override
  State<OpeningShop> createState() => _OpeningShopState();
}

class _OpeningShopState extends State<OpeningShop> {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _open = true);
    });
  }

  @override
  Widget build(BuildContext context) =>
      ShopFront(open: _open ? 1 : 0, name: widget.name, height: widget.height);
}
