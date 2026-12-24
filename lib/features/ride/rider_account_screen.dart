import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/page.dart';

class RiderAccountScreen extends ConsumerWidget {
  const RiderAccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => const AppPage(title: 'Account');
}
